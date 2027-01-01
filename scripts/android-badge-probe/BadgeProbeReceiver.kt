package com.langlicai.portfolio

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest

/** Debug-only receiver. Register in the isolated probe manifest only. */
class BadgeProbeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "com.langlicai.portfolio.BADGE_PROBE") return
        val result = goAsync()
        val app = context.applicationContext
        Thread {
            try {
                val dir = File(app.filesDir, "badgeprobe").apply { mkdirs() }
                val report = JSONArray()
                val start = intent.getIntExtra("start", 0).coerceIn(0, entries.size)
                val count = intent.getIntExtra("count", entries.size).coerceAtLeast(0)
                for ((symbol, resource) in entries.drop(start).take(count)) {
                    val row = JSONObject().put("symbol", symbol).put("expectedResource", resource)
                    try {
                        val id = app.resources.getIdentifier(resource, "drawable", app.packageName)
                        check(id != 0) { "Missing resource $resource" }
                        val bitmap = checkNotNull(StockBadges.render(app, symbol, 512)) { "Render failed" }
                        val file = File(dir, resource + ".png")
                        file.outputStream().use { check(bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)) }
                        bitmap.recycle()
                        val digest = MessageDigest.getInstance("SHA-256").digest(file.readBytes())
                            .joinToString("") { "%02x".format(it) }
                        row.put("sha256", digest).put("file", file.name).put("ok", true)
                    } catch (e: Exception) {
                        row.put("ok", false).put("error", e.toString())
                    }
                    report.put(row)
                }
                val manifest = if (intent.hasExtra("start")) "manifest-$start.json" else "manifest.json"
                File(dir, manifest).writeText(report.toString(2))
                Log.i("BadgeProbe", "Finished ${report.length()} entries in ${dir.absolutePath}")
            } catch (e: Exception) {
                Log.e("BadgeProbe", "Export failed", e)
            } finally {
                result.finish()
            }
        }.start()
    }
    companion object {
        private val entries = listOf(
            "SPCX" to "ic_spacex_mark",
            "BFLR" to "share_bflr",
            "FTHM" to "share_fthm",
            "HK00001" to "stock_hk00001",
            "HK00002" to "stock_hk00002",
            "HK00005" to "stock_hk00005",
            "HK00011" to "stock_hk00011",
            "HK00016" to "stock_hk00016",
            "HK00020" to "stock_hk00020",
            "HK00027" to "stock_hk00027",
            "HK00066" to "stock_hk00066",
            "HK00100" to "stock_hk00100",
            "HK00101" to "stock_hk00101",
            "HK00175" to "stock_hk00175",
            "HK00267" to "stock_hk00267",
            "HK00388" to "stock_hk00388",
            "HK00669" to "stock_hk00669",
            "HK00688" to "stock_hk00688",
            "HK00700" to "stock_hk00700",
            "HK00823" to "stock_hk00823",
            "HK00857" to "stock_hk00857",
            "HK00883" to "stock_hk00883",
            "HK00939" to "stock_hk00939",
            "HK00941" to "stock_hk00941",
            "HK00981" to "stock_hk00981",
            "HK01024" to "stock_hk01024",
            "HK01093" to "stock_hk01093",
            "HK01177" to "stock_hk01177",
            "HK01211" to "stock_hk01211",
            "HK01288" to "stock_hk01288",
            "HK01299" to "stock_hk01299",
            "HK01336" to "stock_hk01336",
            "HK01347" to "stock_hk01347",
            "HK01398" to "stock_hk01398",
            "HK01810" to "stock_hk01810",
            "HK01876" to "stock_hk01876",
            "HK01919" to "stock_hk01919",
            "HK02007" to "stock_hk02007",
            "HK02015" to "stock_hk02015",
            "HK02020" to "stock_hk02020",
            "HK02269" to "stock_hk02269",
            "HK02318" to "stock_hk02318",
            "HK02331" to "stock_hk02331",
            "HK02359" to "stock_hk02359",
            "HK02382" to "stock_hk02382",
            "HK02388" to "stock_hk02388",
            "HK02513" to "stock_hk02513",
            "HK02628" to "stock_hk02628",
            "HK02888" to "stock_hk02888",
            "HK03328" to "stock_hk03328",
            "HK03690" to "stock_hk03690",
            "HK03750" to "stock_hk03750",
            "HK03800" to "stock_hk03800",
            "HK03931" to "stock_hk03931",
            "HK03968" to "stock_hk03968",
            "HK03988" to "stock_hk03988",
            "HK06030" to "stock_hk06030",
            "HK06082" to "stock_hk06082",
            "HK06837" to "stock_hk06837",
            "HK09618" to "stock_hk09618",
            "HK09633" to "stock_hk09633",
            "HK09660" to "stock_hk09660",
            "HK09866" to "stock_hk09866",
            "HK09868" to "stock_hk09868",
            "HK09888" to "stock_hk09888",
            "HK09926" to "stock_hk09926",
            "HK09961" to "stock_hk09961",
            "HK09988" to "stock_hk09988",
            "HK09999" to "stock_hk09999",
            "WBD" to "stock_wbd",
        )
    }
}
