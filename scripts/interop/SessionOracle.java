package com.langlicai.portfolio;

import java.math.BigDecimal;
import java.time.ZonedDateTime;
import java.util.*;

public final class SessionOracle {
    static long time(String local) { return ZonedDateTime.parse(local+"-05:00[America/New_York]").toInstant().toEpochMilli(); }
    static BigDecimal n(int value) { return BigDecimal.valueOf(value); }
    static Ledger.Entry entry(String kind,String symbol,String time,int amount,int shares,int price) {
        return new Ledger.Entry(UUID.randomUUID().toString(),kind,"USD",symbol,symbol,"",time(time),n(amount),n(shares),n(price));
    }
    static void emit(String name,List<Ledger.Entry> entries,Set<String> priced) {
        long start=time("2026-12-29T16:00:00"), end=time("2026-12-30T10:59:00"), now=time("2026-12-30T11:00:00");
        Map<String,SessionPnl.Mark> marks=new HashMap<>();
        Map<String,BigDecimal> fallback=new HashMap<>();
        for(String symbol:priced) {
            marks.put(symbol,new SessionPnl.Mark(symbol,"USD",start,end,n(100),n(110)));
            fallback.put(symbol,n(110));
        }
        SessionPnl.Result result=SessionPnl.calculatePartial(entries,marks,Map.of("USD",start),fallback,now,false);
        System.out.println(String.join("|",name,result.pnl.getOrDefault("USD",BigDecimal.ZERO).toPlainString(),
            result.openingAssets.getOrDefault("USD",BigDecimal.ZERO).toPlainString(),""+result.available,""+result.unavailable));
    }
    public static void main(String[] args) {
        emit("partial",List.of(
            entry("deposit","","2026-12-28T10:00:00",1000,0,0),
            entry("buy","AAPL","2026-12-28T10:01:00",100,1,100),
            entry("buy","MSFT","2026-12-28T10:02:00",100,1,100)),Set.of("AAPL"));
        emit("roundtrip",List.of(
            entry("deposit","","2026-12-29T10:00:00",1000,0,0),
            entry("deposit","","2026-12-30T09:45:00",200,0,0),
            entry("buy","AAPL","2026-12-30T09:50:00",100,1,100),
            entry("sell","AAPL","2026-12-30T10:30:00",110,1,110)),Set.of());
        emit("sold",List.of(
            entry("deposit","","2026-12-28T10:00:00",1000,0,0),
            entry("buy","AAPL","2026-12-28T10:01:00",100,1,100),
            entry("sell","AAPL","2026-12-30T10:30:00",105,1,105)),Set.of("AAPL"));
    }
}
