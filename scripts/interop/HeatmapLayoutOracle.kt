package com.langlicai.portfolio

// Compiled alongside MapBox and HeatmapTreemap extracted from Android source.
fun main() {
    val cases = listOf(
        MapBox(0.0, 0.0, 319.0, 521.0) to listOf(100.0, 30.0, 20.0, 10.0, 9.0, 4.0, 0.0, null, 1.0),
        MapBox(4.0, 8.0, 720.0, 142.0) to listOf(5.0, 5.0, 5.0, 5.0, 0.0, null),
        MapBox(0.0, 0.0, 601.0, 911.0) to (1..40).map { if (it % 7 == 0) null else (it * it).toDouble() },
        MapBox(0.0, 0.0, 320.0, 320.0) to listOf(1.0, 1.0, 1.0, 1.0)
    )
    fun rect(b: MapBox) = "[${b.x},${b.y},${b.w},${b.h}]"
    val json = cases.joinToString(",\n") { (bounds, weights) ->
        val input = weights.mapIndexed { i, w -> "{\"id\":$i,\"weight\":${w ?: 0.0}}" }.joinToString(",")
        val output = HeatmapTreemap.layout(weights.mapIndexed { i, w -> i to w }, bounds)
            .joinToString(",") { (id, box) -> "{\"id\":$id,\"rect\":${rect(box)}}" }
        "{\"bounds\":${rect(bounds)},\"input\":[$input],\"output\":[$output]}"
    }
    println("[$json]")
}
