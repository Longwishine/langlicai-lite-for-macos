package com.langlicai.portfolio;

import java.time.*;
import java.util.*;

/**
 * Emits calendar projections from the Android implementation for Swift parity tests.
 * Compile with javac alongside Ledger, MarketCalendar, TencentQuotes, ExtendedSession,
 * TrendRanges and TrendGrouping from the Android checkout. Run this class and pass
 * its output file as NATIVE_LITE_TREND_ORACLE when running AndroidFinancialProjectionTests.
 */
public final class TrendProjectionOracle {
    private static final String[][] CASES = {
        {"2026-12-28T01:30:00Z", "USD"}, // Sunday evening, Monday trade date
        {"2026-12-28T07:30:00Z", "USD"}, // Monday overnight
        {"2026-12-28T09:00:00Z", "USD"}, // Monday premarket
        {"2026-12-26T01:30:00Z", "USD"}, // Friday postmarket
        {"2026-03-09T00:30:00Z", "USD"}, // DST Sunday overnight
        {"2027-01-01T01:30:00Z", "USD"}, // holiday edge
        {"2026-12-28T01:30:00Z", "USD,HKD"},
        {"2026-12-28T01:30:00Z", "USD,HKD,CNY"},
        {"2026-12-31T16:30:00Z", "HKD"},
        {"2027-01-04T01:30:00Z", "CNY"},
        {"2026-01-01T16:30:00Z", "HKD"},
        {"2026-05-01T01:00:00Z", "CNY"},
    };

    public static void main(String[] args) {
        for (String[] row : CASES) {
            Set<String> markets = new HashSet<>(Arrays.asList(row[1].split(",")));
            long time = Instant.parse(row[0]).toEpochMilli();
            for (int interval = 4; interval <= 6; interval++) {
                long key = TrendGrouping.key(time, interval, markets);
                LocalDate date;
                if (interval == 4) date = LocalDate.ofEpochDay(key);
                else if (interval == 5) date = LocalDate.ofEpochDay(key * 7L - 3L);
                else date = LocalDate.of(Math.toIntExact(key / 12), (int)(key % 12) + 1, 1);
                System.out.println(row[0] + "|" + row[1] + "|" + interval + "|" + date);
            }
        }
        Set<String> usd = Collections.singleton("USD");
        long first = LocalDate.of(2026, 12, 23).toEpochDay();
        long last = LocalDate.of(2026, 12, 28).toEpochDay();
        System.out.println("slots|USD|4|" + TrendGrouping.slots(Arrays.asList(first, last), 4, usd));
    }
}
