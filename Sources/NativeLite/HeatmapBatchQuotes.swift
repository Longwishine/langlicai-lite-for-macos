import Foundation

enum HeatmapBatchQuotes {
    private static func scan(_ symbols:[String],columns:[String]) async -> [String:[Any]] {
        let unique=symbols.uniqued()
        guard !unique.isEmpty else { return [:] }
        let chunks=stride(from:0,to:unique.count,by:125).map { Array(unique[$0..<min($0+125,unique.count)]) }
        return await withTaskGroup(of:[String:[Any]].self,returning:[String:[Any]].self) { group in
            var next=0, result:[String:[Any]]=[:]
            func start(_ i:Int) {
                let chunk=chunks[i]
                group.addTask { await scanChunk(chunk,columns:columns) }
            }
            while next<min(4,chunks.count) && !Task.isCancelled { start(next); next+=1 }
            for await part in group {
                guard !Task.isCancelled else { group.cancelAll(); break }
                result.merge(part) { old,_ in old }
                if next<chunks.count { start(next); next+=1 }
            }
            return result
        }
    }
    private static func scanChunk(_ symbols:[String],columns:[String]) async -> [String:[Any]] {
        guard !symbols.isEmpty else { return [:] }
        let payload:[String:Any]=[
            "filter":[["left":"name","operation":"in_range","right":symbols]],
            "columns":columns,"range":[0,symbols.count+120]
        ]
        var request=URLRequest(url:URL(string:"https://scanner.tradingview.com/america/scan")!,timeoutInterval:6)
        request.httpMethod="POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.setValue("Mozilla/5.0",forHTTPHeaderField:"User-Agent")
        request.httpBody=try? JSONSerialization.data(withJSONObject:payload)
        guard let (bytes,response)=try? await URLSession.shared.data(for:request),
              (response as? HTTPURLResponse)?.statusCode==200, bytes.count<4_194_304,
              let root=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              let rows=root["data"] as? [[String:Any]] else { return [:] }
        let allowed=Set(["NASDAQ","NYSE","AMEX","CBOE"]), wanted=Set(symbols)
        var result:[String:[Any]]=[:]
        for row in rows {
            guard let data=row["d"] as? [Any], data.count>=2, let name=data[0] as? String,
                  wanted.contains(name), let exchange=data[1] as? String, allowed.contains(exchange.uppercased()) else { continue }
            result[name]=data
        }
        return result
    }
    static func parse(_ rows:[String:[Any]],regular:[String:Quote],phase:ExchangeCalendar.Phase,now:Date) -> [String:ExtendedMark] {
        guard phase == .pre || phase == .post, let last=ExchangeCalendar.latestClosed(now,.usd) else { return [:] }
        let start=ExchangeCalendar.close(last,.usd)
        let priceIndex=phase == .pre ? 3 : 5
        var result:[String:ExtendedMark]=[:]
        for (symbol,row) in rows where row.count>priceIndex+1 {
            guard let q=regular[symbol], q.price>0, q.sourceTime<=now,
                  ExchangeCalendar.calendar(.usd).isDate(q.sourceTime,inSameDayAs:last),
                  let price=number(row[priceIndex]), price>0, let seconds=number(row[priceIndex+1]), seconds>1_500_000_000 else { continue }
            let stamp=Date(timeIntervalSince1970:seconds)
            guard stamp<=now, ExchangeCalendar.phase(stamp)==phase,
                  now.timeIntervalSince(stamp)<=900 else { continue }
            let quote=Quote(symbol:symbol,name:q.name,price:Decimal(price),previousClose:q.price,sourceTime:stamp,
                fetchedAt:now,capitalization:q.capitalization,fiveDay:q.fiveDay,tenDay:q.tenDay,year:q.year,
                vendor:"TradingView",turnover:q.turnover,fiveMinute:q.fiveMinute)
            result[symbol]=ExtendedMark(quote:quote,phase:phase,start:start,source:"TradingView")
        }
        return result
    }
    static func number(_ value:Any) -> Double? {
        guard !(value is NSNull), let n=Double(String(describing:value)), n.isFinite else { return nil }
        return n
    }
    static func session(_ regular:[String:Quote],phase:ExchangeCalendar.Phase,now:Date) async -> [String:ExtendedMark] {
        let symbols=regular.keys.filter {currencyForSymbol($0) == .usd}.sorted()
        guard phase == .pre || phase == .post else { return [:] }
        let rows=await scan(symbols,columns:["name","exchange","close","premarket_close","premarket_time","postmarket_close","postmarket_time"])
        return parse(rows,regular:regular,phase:phase,now:Date())
    }
    static func fiveMinute(_ regular:[String:Quote]) async -> [String:Double] {
        let rows=await scan(regular.keys.filter {currencyForSymbol($0) == .usd}.sorted(),columns:["name","exchange","change|5"])
        return rows.compactMapValues { row in row.count>2 ? number(row[2]) : nil }
    }
    static func weekendPost(_ regular:[String:Quote],now:Date) async -> [String:WeekendQuote] {
        guard let (start,_)=ExchangeCalendar.weekendWindow(now),
              let day=ExchangeCalendar.latestClosed(now,.usd) else { return [:] }
        let close=ExchangeCalendar.close(day,.usd)
        let rows=await scan(regular.keys.filter {currencyForSymbol($0) == .usd}.sorted(),
            columns:["name","exchange","close","premarket_close","premarket_time","postmarket_close","postmarket_time"])
        var result:[String:WeekendQuote]=[:]
        for (s,row) in rows where regular[s] != nil && row.count>6 {
            guard let price=number(row[5]), let seconds=number(row[6]), price>0 else { continue }
            let date=Date(timeIntervalSince1970:seconds)
            guard date>=close, date<=start.addingTimeInterval(1200), date<=now,
                  let base=regular[s]?.price, WeekendMarket.sane(Decimal(price),base) else { continue }
            result[s]=WeekendQuote(price:Decimal(price),time:date,source:"TradingView",
                spotPrice:Decimal(price),spotTime:date,spotSource:"TradingView 盘后")
        }
        return result
    }
    static func overnight(_ regular:[String:Quote],now:Date) async -> [String:ExtendedMark] {
        guard ExchangeCalendar.phase(now) == .night, let day=ExchangeCalendar.latestClosed(now,.usd) else { return [:] }
        let start=ExchangeCalendar.close(day,.usd)
        let symbols=regular.keys.filter { currencyForSymbol($0) == .usd && $0.range(of:"^[A-Z][A-Z0-9.\\-]{0,19}$",options:.regularExpression) != nil }.sorted()
        return await withTaskGroup(of:[String:ExtendedMark].self,returning:[String:ExtendedMark].self) { group in
            for i in stride(from:0,to:symbols.count,by:125) {
                let chunk=Array(symbols[i..<min(i+125,symbols.count)])
                group.addTask { await boats(chunk,regular:regular,start:start,now:now) }
            }
            var result:[String:ExtendedMark]=[:]
            for await part in group { result.merge(part) {old,new in new.quote.sourceTime>=old.quote.sourceTime ? new : old} }
            return result
        }
    }
    private static func boats(_ symbols:[String],regular:[String:Quote],start:Date,now:Date) async -> [String:ExtendedMark] {
        guard !symbols.isEmpty else { return [:] }
        let wanted=Set(symbols)
        var request=URLRequest(url:URL(string:"wss://data.tradingview.com/socket.io/websocket")!)
        request.setValue("https://www.tradingview.com",forHTTPHeaderField:"Origin")
        request.setValue("Mozilla/5.0",forHTTPHeaderField:"User-Agent")
        let socket=URLSession.shared.webSocketTask(with:request)
        socket.resume()
        let timeout=Task { try? await Task.sleep(for:.seconds(10)); if !Task.isCancelled { socket.cancel(with:.goingAway,reason:nil) } }
        defer { timeout.cancel(); socket.cancel(with:.normalClosure,reason:nil) }
        let session="qs_"+UUID().uuidString.replacingOccurrences(of:"-",with:"")
        func send(_ method:String,_ args:[String]) async throws {
            let bytes=try JSONSerialization.data(withJSONObject:["m":method,"p":args])
            try await socket.send(.string("~m~\(bytes.count)~m~"+String(decoding:bytes,as:UTF8.self)))
        }
        var result:[String:ExtendedMark]=[:], seen=Set<String>()
        do {
            try await send("set_auth_token",["unauthorized_user_token"])
            try await send("quote_create_session",[session])
            try await send("quote_set_fields",[session,"lp","lp_time","volume"])
            try await send("quote_add_symbols",[session]+symbols.map {"BOATS:"+$0})
            for _ in 0..<2048 {
                if Task.isCancelled || seen.count==symbols.count { break }
                let message=try await socket.receive()
                let text:String
                switch message { case .string(let s): text=s; case .data(let d): text=String(decoding:d,as:UTF8.self); @unknown default: continue }
                let parts=text.components(separatedBy:"~m~")
                for part in parts where part.first=="{" {
                    guard let obj=try? JSONSerialization.jsonObject(with:Data(part.utf8)) as? [String:Any],
                          let method=obj["m"] as? String, ["qsd","symbol_error"].contains(method),
                          let p=obj["p"] as? [Any], p.count>1, p[0] as? String==session,
                          let row=p[1] as? [String:Any], let ticker=row["n"] as? String,
                          ticker.hasPrefix("BOATS:") else { continue }
                    let symbol=String(ticker.dropFirst(6))
                    guard let q=regular[symbol], wanted.contains(symbol) else { continue }
                    seen.insert(symbol)
                    guard row["s"] as? String=="ok", let v=row["v"] as? [String:Any],
                          let price=v["lp"] as? Double, price>0, let seconds=v["lp_time"] as? Double,
                          let volume=v["volume"] as? Double, volume>0 else { continue }
                    let date=Date(timeIntervalSince1970:seconds)
                    guard date<=now, now.timeIntervalSince(date)<=900, ExchangeCalendar.phase(date) == .night else { continue }
                    let quote=Quote(symbol:symbol,name:q.name,price:Decimal(price),previousClose:q.price,sourceTime:date,
                        fetchedAt:now,capitalization:q.capitalization,fiveDay:q.fiveDay,tenDay:q.tenDay,year:q.year,
                        vendor:"BOATS",turnover:q.turnover,fiveMinute:q.fiveMinute)
                    result[symbol]=ExtendedMark(quote:quote,phase:.night,start:start,source:"BOATS")
                }
                if let heartbeat=parts.first(where:{$0.hasPrefix("~h~")}) {
                    try await socket.send(.string("~m~\(heartbeat.utf8.count)~m~"+heartbeat))
                }
            }
        } catch {}
        return result
    }
}
