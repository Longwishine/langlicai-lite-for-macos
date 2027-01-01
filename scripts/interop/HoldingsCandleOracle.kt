package com.langlicai.portfolio

import java.math.BigDecimal
import java.time.LocalDate
import java.time.ZoneId
import java.util.TreeMap

// Minimal types for the unmodified Android reducer extracted by the test script.
internal object Ledger { data class Position(val symbol:String,val shares:BigDecimal) }
internal data class Candle(val time:Long,val open:Double,val close:Double,val high:Double,val low:Double)
internal object TrendPlot {
    data class Candle(val key:Long,val time:Long,val open:Double,val high:Double,val low:Double,val close:Double)
}

fun main() {
    val zone=ZoneId.of("America/New_York")
    val positions=listOf("A" to "2.5", "B" to "6", "C" to "26").map {
        Ledger.Position(it.first,BigDecimal(it.second))
    }
    val rates=mapOf("A" to BigDecimal.ONE,"B" to BigDecimal("0.125"),"C" to BigDecimal("0.5"))
    for (period in listOf("daily","weekly","monthly")) {
        var day=LocalDate.of(2020,1,6)
        val maps=positions.mapIndexed { j,p ->
            var date=day
            val map=TreeMap<Long,Candle>()
            for (i in 0 until 75) {
                val time=date.atTime(12,0).atZone(zone).toInstant().toEpochMilli()
                val open=100.0+j*20+i*0.25
                val close=open+((i+j)%5-2)*0.5
                map[i.toLong()]=Candle(time,open,close,maxOf(open,close)+1,minOf(open,close)-1)
                date=when (period) {
                    "daily" -> { var next=date.plusDays(1); while(next.dayOfWeek.value>5) next=next.plusDays(1); next }
                    "weekly" -> date.plusWeeks(1)
                    else -> date.plusMonths(1)
                }
            }
            p.symbol to map
        }.toMap()
        val keys=(15L until 75L).toList()
        for (bar in AndroidHoldingsReducer.buildWeightedCandles(keys,positions,maps,rates,BigDecimal("123.45"))) {
            println("$period|${bar.time}|${bar.open}|${bar.high}|${bar.low}|${bar.close}")
        }
    }
}
