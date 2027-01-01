import Foundation
func measure(_ s:String,_ size:Float) -> Float {
    s.utf16.reduce(0) {$0+($1>127 ? size : size*0.58)}
}
func fit(_ s:String,_ size:Float,_ w:Float) -> String {
    HeatmapTileTextMetrics.fit(s,size:size,maxWidth:w,measureText:measure)
}
// The oracle uses deterministic glyph widths. Real font rendering is tested separately.
enum HeatmapCanvasTypography {
    static func measure(_ text:String,size:CGFloat) -> CGFloat { 0 }
}
while let line=readLine() {
    let p=line.components(separatedBy:"|")
    guard p.count==13,let w=Float(p[0]),let h=Float(p[1]) else { fatalError("invalid input") }
    let s=HeatmapTileLabelSpec.resolve(width:w,height:h,tileTitle:p[2],symbol:p[3]=="~" ? nil : p[3],
        percentText:p[4],hasLogo:p[5]=="true",measureText:measure,fitText:fit)
    let expected=[p[6],p[7],p[8],p[9],p[10],p[11],p[12]]
    let actual=[String(s.showLogo),String(s.logoSide),String(s.logoGap),s.title,String(s.titleSize),String(s.showPct),String(s.pctSize)]
    func close(_ i:Int) -> Bool {
        if [1,2,4,6].contains(i),let a=Float(actual[i]),let b=Float(expected[i]) { return abs(a-b)<0.0005 }
        return actual[i]==expected[i]
    }
    if !(0..<7).allSatisfy(close) {
        fputs("Mismatch: \(line) actual=\(actual)\n",stderr); exit(1)
    }
}
