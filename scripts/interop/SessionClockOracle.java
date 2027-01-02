package com.langlicai.portfolio;

import java.time.*;

/** Emits exchange-clock decisions from the Android implementation. */
public final class SessionClockOracle {
    public static void main(String[] args) {
        int[] minutes = {0, 120, 239, 240, 569, 570, 779, 780, 959, 960, 1019, 1020, 1199, 1200, 1439};
        for (LocalDate day=LocalDate.of(2026,1,1); day.isBefore(LocalDate.of(2028,1,1)); day=day.plusDays(1)) {
            for (int minute : minutes) {
                long now=day.atTime(minute/60,minute%60).atZone(MarketCalendar.NEW_YORK).toInstant().toEpochMilli();
                ZonedDateTime local=Instant.ofEpochMilli(now).atZone(MarketCalendar.NEW_YORK);
                int m=local.getHour()*60+local.getMinute();
                String phase=switch (ExtendedSession.phase(now)) {
                    case PREMARKET -> "pre";
                    case POSTMARKET -> "post";
                    case OVERNIGHT -> "night";
                    case OTHER -> MarketCalendar.tradingDay(local.toLocalDate(),"USD") &&
                        m>=570 && m<MarketCalendar.closeMinutes(local.toLocalDate(),"USD") ? "regular" : "closed";
                };
                long[] weekend=MarketCalendar.weekendWindow(now);
                System.out.println(now+"|"+phase+"|"+(weekend==null ? "-|-" : weekend[0]+"|"+weekend[1]));
            }
        }
    }
}
