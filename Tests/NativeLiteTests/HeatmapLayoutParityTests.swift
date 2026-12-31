import XCTest
@testable import NativeLite

final class HeatmapLayoutParityTests:XCTestCase {
    private struct Sample:Decodable {
        struct Input:Decodable { let id:Int; let weight:Double }
        struct Output:Decodable { let id:Int; let rect:[Double] }
        let bounds:[Double]
        let input:[Input]
        let output:[Output]
    }
    func testAndroidTreemapOracle() throws {
        let url=try XCTUnwrap(Bundle.module.url(forResource:"heatmap-layout",withExtension:"json",subdirectory:"Fixtures"))
        let samples=try JSONDecoder().decode([Sample].self,from:Data(contentsOf:url))
        XCTAssertFalse(samples.isEmpty)
        for sample in samples {
            XCTAssertEqual(sample.bounds.count,4)
            let b=sample.bounds
            let bounds=CGRect(x:b[0],y:b[1],width:b[2],height:b[3])
            let rows=sample.input.map {
                (CatalogStock(id:String($0.id),name:String($0.id),group:"测试"),$0.weight)
            }
            let tiles=tileLayout(rows,in:bounds)
            XCTAssertEqual(tiles.count,sample.output.count)
            for (tile,expected) in zip(tiles,sample.output) {
                XCTAssertEqual(tile.stock.id,String(expected.id))
                let actual=[tile.rect.minX,tile.rect.minY,tile.rect.width,tile.rect.height]
                XCTAssertEqual(expected.rect.count,4)
                for (a,e) in zip(actual,expected.rect) {
                    XCTAssertEqual(Double(a),e,accuracy:0.000001)
                }
            }
        }
    }
}
