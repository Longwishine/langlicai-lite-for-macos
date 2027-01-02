import Foundation
import CoreFoundation

/// Public TradingView BOATS snapshots. Requests contain symbols only.
enum BoatsBatchQuotes {
    static let batchSize=20
    static let concurrency=3
    static let maxBytes=1_048_576

    struct Window:Equatable {
        let start:Date
        let end:Date
        let close:Date
    }
    static func window(at now:Date) -> Window? {
        guard ExchangeCalendar.phase(now) == .night,
              let day=ExchangeCalendar.latestClosed(now,.usd) else { return nil }
        let cal=ExchangeCalendar.calendar(.usd)
        let today=cal.startOfDay(for:now)
        let tradeDay=cal.component(.hour,from:now)>=20 ? cal.date(byAdding:.day,value:1,to:today)! : today
        guard let prior=cal.date(byAdding:.day,value:-1,to:tradeDay) else { return nil }
        return Window(start:ExchangeCalendar.at(prior,minute:1200,currency:.usd),
                      end:ExchangeCalendar.at(tradeDay,minute:240,currency:.usd),
                      close:ExchangeCalendar.close(day,.usd))
    }
    static func batches(_ symbols:[String]) -> [[String]] {
        let valid=Set(symbols.filter {
            currencyForSymbol($0) == .usd &&
            $0.range(of:"^[A-Z][A-Z0-9.\\-]{0,19}$",options:.regularExpression) != nil
        }).sorted()
        return stride(from:0,to:valid.count,by:batchSize).map {
            Array(valid[$0..<min($0+batchSize,valid.count)])
        }
    }

    /// A frame may span multiple WebSocket messages, and one message may carry several frames.
    struct Decoder {
        private(set) var buffer=Data()
        enum Failure:Error { case malformed }
        mutating func append(_ bytes:Data) throws -> [Data] {
            guard bytes.count<=BoatsBatchQuotes.maxBytes, buffer.count+bytes.count<=BoatsBatchQuotes.maxBytes else {
                throw Failure.malformed
            }
            buffer.append(bytes)
            let marker=Data("~m~".utf8)
            var frames:[Data]=[]
            while buffer.count>=3 {
                guard buffer.starts(with:marker) else { throw Failure.malformed }
                guard let second=buffer.range(of:marker,options:[],in:3..<buffer.count) else {
                    if buffer.count>20 { throw Failure.malformed }
                    break
                }
                guard second.lowerBound>3, second.lowerBound<=13,
                      let length=Int(String(decoding:buffer[3..<second.lowerBound],as:UTF8.self)),
                      length>=0, length<=BoatsBatchQuotes.maxBytes else { throw Failure.malformed }
                let end=second.upperBound+length
                guard end<=buffer.count else { break }
                frames.append(Data(buffer[second.upperBound..<end]))
                buffer=Data(buffer.dropFirst(end))
            }
            return frames
        }
    }

    struct Snapshot {
        let session:String
        let requested:Set<String>
        private(set) var fields:[String:[String:Double]]=[:]
        private var finished:Set<String>=[]
        init(session:String,symbols:[String]) {
            self.session=session
            requested=Set(symbols.map {"BOATS:"+$0})
        }
        var complete:Bool {
            requested.allSatisfy { ticker in
                if finished.contains(ticker) { return true }
                guard let row=fields[ticker] else { return false }
                return row["lp"] != nil && row["lp_time"] != nil && row["volume"] != nil
            }
        }
        mutating func consume(_ bytes:Data) {
            guard let obj=try? JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                  let method=obj["m"] as? String, let p=obj["p"] as? [Any],
                  p.first as? String==session, p.count>=2 else { return }
            if method=="quote_completed", let ticker=p[1] as? String, requested.contains(ticker) {
                finished.insert(ticker); return
            }
            guard method=="qsd" || method=="symbol_error",
                  let row=p[1] as? [String:Any], let ticker=row["n"] as? String,
                  requested.contains(ticker) else { return }
            if row["s"] as? String != "ok" || method=="symbol_error" {
                finished.insert(ticker); return
            }
            guard let values=row["v"] as? [String:Any] else { return }
            for key in ["lp","lp_time","volume"] {
                if let n=BoatsBatchQuotes.number(values[key]), n.isFinite {
                    fields[ticker,default:[:]][key]=n
                }
            }
        }
        func marks(regular:[String:Quote],window:Window,observedAt:Date) -> [String:ExtendedMark] {
            var result:[String:ExtendedMark]=[:]
            for (ticker,row) in fields where requested.contains(ticker) {
                let symbol=String(ticker.dropFirst(6))
                guard let q=regular[symbol], let price=row["lp"], price>0, price<1e20,
                      let volume=row["volume"], volume>0,
                      let seconds=row["lp_time"], seconds>0 else { continue }
                let stamp=Date(timeIntervalSince1970:seconds)
                guard stamp>=window.start, stamp<window.end, stamp<=observedAt,
                      ExchangeCalendar.phase(stamp) == .night,
                      observedAt>=window.start, observedAt<window.end else { continue }
                let tick=NightQuotePolicy.Tick(ticker:ticker,price:Decimal(price),time:stamp,volume:Decimal(volume))
                // Tencent may stamp the official close one second after the
                // bell. Anchor a verified close to the policy's session key.
                let cal=ExchangeCalendar.calendar(.usd)
                let closeVerified=q.sourceTime>=window.close && q.sourceTime<=window.close.addingTimeInterval(60) &&
                    q.sourceTime<=observedAt && cal.isDate(q.sourceTime,inSameDayAs:window.close)
                let scanner=closeVerified ? NightQuotePolicy.Regular(ticker:nil,price:q.price,time:window.close) : nil
                guard let selected=NightQuotePolicy.select(symbol:symbol,boat:tick,primary:[],scanner:scanner,now:observedAt)
                else { continue }
                let quote=Quote(symbol:symbol,name:q.name,price:selected.price,
                    previousClose:selected.baseline,sourceTime:selected.time,fetchedAt:observedAt,
                    capitalization:q.capitalization,fiveDay:q.fiveDay,tenDay:q.tenDay,year:q.year,
                    vendor:"BOATS",turnover:q.turnover,fiveMinute:q.fiveMinute)
                result[symbol]=ExtendedMark(quote:quote,phase:selected.phase,start:selected.start,source:"BOATS")
            }
            return result
        }
        func evidence(window:Window,observedAt:Date,marks:[String:ExtendedMark],successful:Bool) -> [String:NightEvidenceState] {
            var result:[String:NightEvidenceState]=[:]
            for ticker in requested {
                let symbol=String(ticker.dropFirst(6))
                guard successful else {
                    result[symbol] = .unavailable
                    continue
                }
                if let fields=fields[ticker] {
                    let state=NightEvidencePolicy.boatsState(ticker:ticker,fields:fields,window:window,now:observedAt)
                    result[symbol]=state == .trade && marks[symbol]==nil ? .unavailable : state
                } else {
                    result[symbol]=successful && complete && finished.contains(ticker) ? .noNight : .unavailable
                }
            }
            return result
        }
    }
    private static func number(_ value:Any?) -> Double? {
        guard let value, !(value is NSNull) else { return nil }
        if let n=value as? NSNumber {
            return CFGetTypeID(n)==CFBooleanGetTypeID() ? nil : n.doubleValue
        }
        return Double(String(describing:value))
    }

    struct EvidenceBatch {
        var marks:[String:ExtendedMark]=[:]
        var evidence:[String:NightEvidenceState]=[:]
        mutating func merge(_ other:Self) {
            marks.merge(other.marks) { old,new in new.quote.sourceTime>=old.quote.sourceTime ? new : old }
            evidence.merge(other.evidence) { _,new in new }
        }
    }
    /// Runs up to three 20-symbol requests at once, returning completed batches by the deadline.
    static func fetch(_ regular:[String:Quote],now:Date,deadline:Date?=nil) async -> [String:ExtendedMark] {
        await fetchEvidence(regular,now:now,deadline:deadline).marks
    }
    static func fetchEvidence(_ regular:[String:Quote],now:Date,deadline:Date?=nil) async -> EvidenceBatch {
        guard let window=window(at:now) else { return EvidenceBatch() }
        let limit=min(deadline ?? now.addingTimeInterval(26),now.addingTimeInterval(26))
        let chunks=batches(Array(regular.keys))
        guard !chunks.isEmpty, Date()<limit, !Task.isCancelled else { return EvidenceBatch() }
        return await withTaskGroup(of:EvidenceBatch.self,returning:EvidenceBatch.self) { group in
            var next=0, result=EvidenceBatch()
            func start(_ i:Int) {
                let chunk=chunks[i]
                group.addTask { await request(chunk,regular:regular,window:window,deadline:limit) }
            }
            while next<min(concurrency,chunks.count) && !Task.isCancelled && Date()<limit {
                start(next); next+=1
            }
            for await part in group {
                if Task.isCancelled { group.cancelAll(); break }
                result.merge(part)
                if next<chunks.count && Date()<limit { start(next); next+=1 }
            }
            return result
        }
    }
    private static func request(_ symbols:[String],regular:[String:Quote],window:Window,deadline:Date) async -> EvidenceBatch {
        guard !symbols.isEmpty, !Task.isCancelled, Date()<deadline else { return EvidenceBatch() }
        var req=URLRequest(url:URL(string:"wss://data.tradingview.com/socket.io/websocket")!)
        req.setValue("https://www.tradingview.com",forHTTPHeaderField:"Origin")
        req.setValue("Mozilla/5.0",forHTTPHeaderField:"User-Agent")
        let socket=URLSession.shared.webSocketTask(with:req)
        socket.maximumMessageSize=maxBytes
        socket.resume()
        let timeout=Task {
            try? await Task.sleep(for:.seconds(max(0,min(10,deadline.timeIntervalSinceNow))))
            if !Task.isCancelled { socket.cancel(with:.goingAway,reason:nil) }
        }
        defer { timeout.cancel(); socket.cancel(with:.normalClosure,reason:nil) }
        let session="qs_"+UUID().uuidString.replacingOccurrences(of:"-",with:"")
        func sendFrame(_ data:Data) async throws {
            try await socket.send(.string("~m~\(data.count)~m~"+String(decoding:data,as:UTF8.self)))
        }
        func send(_ method:String,_ args:[String]) async throws {
            try await sendFrame(JSONSerialization.data(withJSONObject:["m":method,"p":args]))
        }
        return await withTaskCancellationHandler(operation:{
            var decoder=Decoder(), snapshot=Snapshot(session:session,symbols:symbols), successful=false
            do {
                try await send("set_auth_token",["unauthorized_user_token"])
                try await send("quote_create_session",[session])
                try await send("quote_set_fields",[session,"lp","lp_time","volume"])
                try await send("quote_add_symbols",[session]+symbols.map {"BOATS:"+$0})
                for _ in 0..<2048 {
                    if Task.isCancelled || Date()>=deadline || snapshot.complete { break }
                    let message=try await socket.receive()
                    let bytes:Data
                    switch message {
                    case .string(let text): bytes=Data(text.utf8)
                    case .data(let data): bytes=data
                    @unknown default: continue
                    }
                    for frame in try decoder.append(bytes) {
                        if frame.starts(with:Data("~h~".utf8)) { try await sendFrame(frame) }
                        else { snapshot.consume(frame) }
                    }
                }
                successful=snapshot.complete
            } catch { successful=false }
            guard !Task.isCancelled else { return EvidenceBatch() }
            let observed=Date()
            let marks=snapshot.marks(regular:regular,window:window,observedAt:observed)
            return EvidenceBatch(marks:marks,evidence:snapshot.evidence(window:window,observedAt:observed,
                                                                        marks:marks,successful:successful))
        },onCancel:{ socket.cancel(with:.goingAway,reason:nil) })
    }
}
