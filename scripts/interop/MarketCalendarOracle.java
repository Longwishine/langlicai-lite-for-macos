package com.langlicai.portfolio;

import java.time.LocalDate;

/** Emits exchange-local dates from the unmodified Android calendar. */
public final class MarketCalendarOracle {
    public static void main(String[] args) {
        LocalDate end=LocalDate.of(2029,1,1);
        for(LocalDate day=LocalDate.of(2026,1,1);day.isBefore(end);day=day.plusDays(1)) {
            for(String currency:new String[]{"USD","CNY","HKD"}) {
                boolean supported=MarketCalendar.supported(day,currency);
                String trading="-", close="-", previous="-";
                if(supported) {
                    trading=Boolean.toString(MarketCalendar.tradingDay(day,currency));
                    close=Integer.toString(MarketCalendar.closeMinutes(day,currency));
                    try { previous=MarketCalendar.previousTradingDay(day,currency).toString(); }
                    catch(IllegalStateException unavailable) { previous="unsupported"; }
                }
                String holiday="USD".equals(currency) ? MarketCalendar.usHolidayName(day) : null;
                System.out.println(day+"|"+currency+"|"+supported+"|"+trading+"|"+close+"|"+previous+"|"+
                    (holiday==null ? "-" : holiday));
            }
        }
    }
}
