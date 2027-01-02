package com.langlicai.portfolio;

import java.math.BigDecimal;
import java.time.*;
import java.util.*;

/** Deterministic cases evaluated by the Android NightQuotePolicy. */
public final class NightQuoteOracle {
    static String val(Object x) { return x==null?"-":x.toString(); }
    static String tick(NightQuotePolicy.Tick t) {
        return t==null?"-":val(t.ticker)+","+val(t.price)+","+t.time+","+val(t.volume);
    }
    static String regular(NightQuotePolicy.Regular r) {
        return r==null?"-":val(r.ticker)+","+val(r.price)+","+r.time;
    }
    static BigDecimal price(Random r) { return BigDecimal.valueOf(1+r.nextInt(200000),2); }
    static BigDecimal volume(Random r) {
        return switch(r.nextInt(5)) { case 0 -> null; case 1 -> BigDecimal.ZERO; default -> BigDecimal.ONE; };
    }
    public static void main(String[] args) {
        Random random=new Random(639281);
        ZoneId zone=MarketCalendar.NEW_YORK;
        int[] minutes={0,180,239,240,360,569,570,960,1199,1200,1320,1439};
        for(int i=0;i<2048;i++) {
            LocalDate day=LocalDate.of(2026,1,1).plusDays(random.nextInt(365));
            int minute=minutes[i%minutes.length];
            long now=day.atTime(minute/60,minute%60,random.nextInt(60)).atZone(zone).toInstant().toEpochMilli();
            String symbol=i%4==0?"ANT":"AAPL";
            long close=MarketCalendar.closeAt(MarketCalendar.latestRegularDay(now,"USD"),"USD");
            long[] window=ExtendedSession.latestOvernightInterval(now);
            long begin=window==null?now-3600000L:window[0], end=window==null?now:window[1];
            long[] times={begin-1,begin,now-900000,now-900001,now-1000,now+5000,now+5001,end};
            NightQuotePolicy.Tick boat=i%17==0?null:new NightQuotePolicy.Tick(
                i%19==0?"BOATS:OTHER":"BOATS:"+symbol,i%23==0?BigDecimal.ZERO:price(random),
                times[random.nextInt(times.length)],volume(random));
            long[] regularTimes={close,close+1,close-60000,close-8*3600000L,close-7*3600000L,now+1,0};
            String[] exchanges={"NASDAQ:","NYSE:","AMEX:"};
            String exchange=exchanges[random.nextInt(3)]+symbol;
            NightQuotePolicy.Regular scanner=i%5==0?null:new NightQuotePolicy.Regular(
                i%7==0?null:exchange,price(random),regularTimes[random.nextInt(regularTimes.length)]);
            List<NightQuotePolicy.Tick> primary=new ArrayList<>();
            for(int j=0,n=random.nextInt(4);j<n;j++) {
                String ticker=random.nextBoolean()?exchange:exchanges[random.nextInt(3)]+symbol;
                if(i%29==0) ticker="NYSE:OTHER";
                primary.add(new NightQuotePolicy.Tick(ticker,price(random),regularTimes[random.nextInt(regularTimes.length)],volume(random)));
            }
            ExtendedSession.Quote selected=NightQuotePolicy.select(symbol,boat,primary,scanner,now);
            StringJoiner ticks=new StringJoiner(";");
            for(var tick:primary) ticks.add(tick(tick));
            String out=selected==null?"-":String.join(",",val(selected.price),val(selected.baseline),
                val(selected.time),val(selected.start),val(selected.phase),val(selected.frozen),val(selected.cached),selected.source);
            System.out.println(String.join("|",symbol,val(now),tick(boat),regular(scanner),ticks.toString(),out));
        }
    }
}
