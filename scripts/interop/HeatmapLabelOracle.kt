fun measure(s:String,size:Float):Float = s.fold(0f) { n,c -> n+if(c.code>127) size else size*.58f }
fun fit(s:String,size:Float,w:Float):String {
    if(measure(s,size)<=w) return s
    val budget=w-measure("…",size)
    if(budget<=0) return ""
    var prefix=""
    for(c in s) {
        if(measure(prefix+c,size)>budget) break
        prefix+=c
    }
    return if(prefix.isEmpty()) "" else prefix+"…"
}
fun main() {
    val widths=listOf(8f,14f,16f,18f,20f,24f,28f,32f,34f,40f,48f,60f,90f,140f,300f)
    val heights=listOf(8f,10f,14f,18f,20f,26f,32f,42f,55f,80f,140f,300f)
    val names=listOf(Triple("贵州茅台","600519","+2.40%"),Triple("英伟达公司全称","NVDA","-1.98%"),
        Triple("NVIDIA Corporation","NVDA","+12.34%"),Triple("半导体与设备","GROUP","—"),
        Triple("AAPL","AAPL","0.00%"),Triple("行业标题",null,"-0.01%"))
    for(w in widths) for(h in heights) for((name,symbol,pct) in names) for(logo in listOf(false,true)) {
        val s=HeatmapTileLayout.resolve(w,h,name,symbol,pct,logo,::measure,::fit)
        println(listOf(w,h,name,symbol?:"~",pct,logo,s.showLogo,s.logoSide,s.logoGap,s.title,s.titleSize,s.showPct,s.pctSize).joinToString("|"))
    }
}
