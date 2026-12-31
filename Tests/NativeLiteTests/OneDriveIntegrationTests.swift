import XCTest
@testable import NativeLite

final class OneDriveIntegrationTests:XCTestCase {
    private static func response(_ request:URLRequest, _ data:Data=Data(), status:Int=200) -> (Data,URLResponse) {
        (data,HTTPURLResponse(url:request.url!,statusCode:status,httpVersion:"HTTP/1.1",headerFields:nil)!)
    }

    @MainActor func testUploadAndRestoreThroughGraphTransport() async throws {
        var files:[String:Data]=[:]
        var requests:[URLRequest]=[]
        let cloud=OneDrive { request in
            requests.append(request)
            let path=request.url!.path
            if request.httpMethod=="PUT" {
                files[path]=request.httpBody
                return Self.response(request)
            }
            guard let data=files[path] else { return Self.response(request,status:404) }
            return Self.response(request,data)
        }
        let entry=Entry(kind:.deposit,currency:.cny,date:Date(timeIntervalSince1970:1_700_000_000.125),amount:1000)
        let saved=SavedPortfolio(entries:[entry],watchlist:["AAPL"])
        try await cloud.upload(saved,quotes:[:],advanced:true)
        XCTAssertEqual(requests.count,5)
        XCTAssertTrue(requests.allSatisfy {$0.url?.host=="graph.microsoft.com"})
        XCTAssertTrue(requests.allSatisfy {$0.value(forHTTPHeaderField:"Authorization")==nil})
        let snapshot=try XCTUnwrap(files.first {$0.key.contains("/NativeLite-")})
        let decoded=try JSONDecoder().decode(NativeSnapshot.self,from:snapshot.value)
        XCTAssertEqual(decoded.portfolio.entries,[entry])
        XCTAssertEqual(decoded.portfolio.watchlist,["AAPL"])
        let ledger=try XCTUnwrap(files.first {$0.key.hasSuffix(".llbackup:/content")})
        XCTAssertEqual(try LedgerBackup.decode(ledger.value),[entry])
        let prefs=try XCTUnwrap(files.first {$0.key.contains("LangLiCai-Lite-Prefs")})
        XCTAssertEqual(try AndroidCloudPreferences.decode(prefs.value).watchlist.map(\.symbol),["AAPL"])
        let asset=try XCTUnwrap(files.first {$0.key.contains("portfolio-holdings-v1")})
        let json=try XCTUnwrap(JSONSerialization.jsonObject(with:asset.value) as? [String:Any])
        XCTAssertEqual(json["kind"] as? String,"stockAccountHoldings")

        let reader=OneDrive { request in
            if request.url?.path.hasSuffix("/items/test-id/content")==true { return Self.response(request,ledger.value) }
            return Self.response(request,status:404)
        }
        let restored=try await reader.download(CloudItem(id:"test-id",name:"LangLiCai-test.llbackup",createdDateTime:nil))
        guard case .ledger(let entries)=restored else { return XCTFail("Expected ledger") }
        XCTAssertEqual(entries,[entry])
    }

    @MainActor func testPaginationRejectsForeignNextLink() async throws {
        var calls=0
        let cloud=OneDrive { request in
            calls += 1
            let json:[String:Any]
            if calls==1 {
                json=["value":[["id":"1","name":"LangLiCai-a.llbackup"]],
                      "@odata.nextLink":"https://graph.microsoft.com/v1.0/me/drive/next"]
            } else {
                json=["value":[["id":"2","name":"NativeLite-b.json"],["id":"3","name":"other.txt"]]]
            }
            return Self.response(request,try JSONSerialization.data(withJSONObject:json))
        }
        let items=try await cloud.list()
        XCTAssertEqual(items.map(\.id),["1","2"])
        XCTAssertEqual(calls,2)
        let unsafe=OneDrive { request in
            Self.response(request,Data(#"{"value":[],"@odata.nextLink":"https://example.com/steal"}"#.utf8))
        }
        do {
            _=try await unsafe.list()
            XCTFail("Foreign pagination link must be rejected")
        } catch let error as URLError { XCTAssertEqual(error.code,.badServerResponse) }
    }

    @MainActor func testPartialUploadFailureStopsBeforePortfolioSnapshot() async throws {
        var paths:[String]=[]
        let cloud=OneDrive { request in
            let path=request.url!.path
            paths.append(path)
            return Self.response(request,status:path.contains("Lite-Prefs") ? 500 : 200)
        }
        do {
            try await cloud.upload(SavedPortfolio(entries:[Entry(kind:.deposit,currency:.cny,amount:100)]),
                                   quotes:[:],advanced:false)
            XCTFail("Expected a partial upload error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("自选与新闻规则同步失败"))
        }
        XCTAssertEqual(paths.count,3)
        XCTAssertFalse(paths.contains {$0.contains("portfolio-holdings-v1")})
    }

    @MainActor func testRetentionPreservesLatestAndDeletesPairedSnapshotOnlyAfterLedger() async throws {
        let now=Date(timeIntervalSince1970:1_800_000_000)
        let formatter=ISO8601DateFormatter()
        func stamp(_ days:Double) -> String { formatter.string(from:now.addingTimeInterval(-days*86400)) }
        let uuid="12345678-1234-1234-1234-123456789ABC"
        let items:[CloudItem]=[
            .init(id:"latest",name:"LangLiCai-Lite-latest.llbackup",createdDateTime:stamp(1)),
            .init(id:"native",name:"LangLiCai-Native-\(uuid).llbackup",createdDateTime:stamp(9)),
            .init(id:"pair",name:"NativeLite-\(uuid).json",createdDateTime:stamp(9)),
            .init(id:"new-native",name:"NativeLite-87654321-1234-1234-1234-123456789ABC.json",createdDateTime:stamp(1)),
            .init(id:"failed",name:"LangLiCai-old.llcloud",createdDateTime:stamp(10)),
            .init(id:"boundary",name:"LangLiCai-boundary.llbackup",createdDateTime:stamp(7)),
            .init(id:"unknown",name:"LangLiCai-unknown.llbackup",createdDateTime:nil),
            .init(id:"other",name:"Other.llbackup",createdDateTime:stamp(20))
        ]
        XCTAssertEqual(Set(CloudBackupRetention.expired(items,now:now).map(\.id)),["native","failed"])
        var deleted:[String]=[]
        let cloud=OneDrive { request in
            if request.httpMethod=="DELETE" {
                let id=request.url!.lastPathComponent
                deleted.append(id)
                return Self.response(request,status:id=="failed" ? 500 : 204)
            }
            let rows=items.map { item -> [String:Any] in
                var row:[String:Any]=["id":item.id,"name":item.name]
                if let date=item.createdDateTime { row["createdDateTime"]=date }
                return row
            }
            return Self.response(request,try JSONSerialization.data(withJSONObject:["value":rows]))
        }
        let count=await cloud.pruneOldBackups(now:now)
        XCTAssertEqual(count,1)
        XCTAssertEqual(Set(deleted),["native","pair","failed"])
        XCTAssertLessThan(try XCTUnwrap(deleted.firstIndex(of:"native")),try XCTUnwrap(deleted.firstIndex(of:"pair")))
    }

    @MainActor func testRetentionDoesNothingWhenListingFailsOrOnlyOneBackupExists() async throws {
        let now=Date(timeIntervalSince1970:1_800_000_000)
        var deletes=0
        let failed=OneDrive { request in
            if request.httpMethod=="DELETE" { deletes += 1 }
            return Self.response(request,status:500)
        }
        let count=await failed.pruneOldBackups(now:now)
        XCTAssertEqual(count,0)
        let only=CloudItem(id:"one",name:"LangLiCai-one.llbackup",createdDateTime:"2020-01-01T00:00:00Z")
        XCTAssertTrue(CloudBackupRetention.expired([only],now:now).isEmpty)
        XCTAssertEqual(deletes,0)
    }
}
