package com.langlicai.portfolio

import java.time.LocalDate

// Minimal types needed by the extracted Android IntradayAxis object.
internal object TencentQuotes {
    data class Quote(val currency:String,val sourceTime:Long,val previousClose:Double?)
}
internal object TrendBackfill {
    data class Point(val time:Long)
}

fun main() {
    for (currency in listOf("USD","HKD","CNY")) {
        for (day in listOf("2026-03-06","2026-03-09","2026-06-02","2026-12-24")) {
            val date=LocalDate.parse(day)
            for (minute in listOf(0,30,60,120,180,270,330,360,390,420,480,570,600,660,690,720,750,780,810,900,960,1020)) {
                val time=date.atStartOfDay().plusMinutes(minute.toLong()).atZone(IntradayAxis.zone(currency)).toInstant().toEpochMilli()
                println("$currency|$time|${IntradayAxis.tradingMinute(time,currency)}")
            }
        }
    }
}
