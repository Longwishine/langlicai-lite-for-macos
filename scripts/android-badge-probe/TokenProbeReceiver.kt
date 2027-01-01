package com.langlicai.portfolio

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest

/** Debug-only export of the same 192px artwork used by Android's marquee. */
class TokenProbeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "com.langlicai.portfolio.TOKEN_PROBE") return
        val result=goAsync()
        val app=context.applicationContext
        Thread {
            try {
                fun pool(id:Int):List<String> {
                    val a=JSONArray(app.resources.openRawResource(id).bufferedReader().use { it.readText() })
                    return (0 until a.length()).map { a.getString(it) }
                }
                val symbols=(pool(R.raw.token_pool_us)+pool(R.raw.token_pool_cn)+
                    "HK00700 HK01398 HK02015 HK01299 HK00688 HK03968 HK09988 HK00005 HK09866 HK02020 HK02359 HK01810 HK03690 HK01024 HK09868 HK00883 HK00175 HK02628 HK02318 HK00388 HK02331 HK01093 HK01919 HK01211".split(" ")).distinct()
                val start=intent.getIntExtra("start",0).coerceIn(0,symbols.size)
                val count=intent.getIntExtra("count",20).coerceIn(1,40)
                val dir=File(app.filesDir,"tokenprobe").apply { mkdirs() }
                val report=JSONArray()
                for (i in start until minOf(start+count,symbols.size)) {
                    val symbol=symbols[i]
                    val row=JSONObject().put("symbol",symbol)
                    try {
                        val bmp=checkNotNull(StockBadges.render(app,symbol,192))
                        val file=File(dir,"token-$i.png")
                        file.outputStream().use { check(bmp.compress(Bitmap.CompressFormat.PNG,100,it)) }
                        bmp.recycle()
                        val hash=MessageDigest.getInstance("SHA-256").digest(file.readBytes()).joinToString("") { "%02x".format(it) }
                        row.put("file",file.name).put("sha256",hash).put("ok",true)
                    } catch (e:Exception) { row.put("ok",false).put("error",e.toString()) }
                    report.put(row)
                }
                File(dir,"manifest-$start.json").writeText(report.toString())
                Log.i("TokenProbe","Finished $start / ${symbols.size}")
            } catch (e:Exception) { Log.e("TokenProbe","Export failed",e) }
            finally { result.finish() }
        }.start()
    }
}
