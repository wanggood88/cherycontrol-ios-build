import XCTest
@testable import CheryCore

final class SupporterFeedTests: XCTestCase {
    private func payload(amount: String = "1234", date: String = "2026-11-30", anonymous: Bool = false) -> Data {
        Data("""
        {"schema_version":1,"entries":[{"id":"D69E9EBB-8B38-40C7-B1D2-03DA5EDB6D73","nickname":"支持者","amount_cents":\(amount),"donated_on":"\(date)","message":"谢谢","is_anonymous":\(anonymous)}]}
        """.utf8)
    }
    func testAnonymousAndHiddenAmountPresentation() throws {
        let entry = try SupporterFeed.decode(payload(amount: "null", anonymous: true)).entries[0]
        XCTAssertEqual(entry.publicName, "匿名支持者")
        XCTAssertEqual(entry.amountText, "金额未公开")
        XCTAssertEqual(try SupporterFeed.decode(payload()).entries[0].amountText, "¥12.34")
    }
    func testInvalidDateMoneyAndSchemaRejected() {
        XCTAssertThrowsError(try SupporterFeed.decode(payload(date: "2026-02-30")))
        XCTAssertThrowsError(try SupporterFeed.decode(payload(amount: "-1")))
        XCTAssertThrowsError(try SupporterFeed.decode(payload(amount: "1.5")))
        XCTAssertThrowsError(try SupporterFeed.decode(Data("{\"schema_version\":2,\"entries\":[]}".utf8)))
        XCTAssertThrowsError(try SupporterFeed.decode(Data(repeating: 32, count: 524_289)))
    }
    func testFeedAddressNeverAcceptsCredentialsOrQuery() {
        XCTAssertTrue(SupporterFeedClient.validURL(URL(string: "https://example.com/api/public/supporters")!))
        for raw in ["https://user:password@example.com/feed", "https://example.com/feed?token=secret", "https://example.com/feed#fragment", "file:///tmp/feed", "http://example.com/feed"] {
            XCTAssertFalse(SupporterFeedClient.validURL(URL(string: raw)!))
        }
    }
    func testStaticTemplatesAndDateOrdering() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let empty = try SupporterFeed.decode(Data(contentsOf: root.appendingPathComponent("ops/supporters/supporters.json")))
        XCTAssertTrue(empty.entries.isEmpty)
        let example = try SupporterFeed.decode(Data(contentsOf: root.appendingPathComponent("ops/supporters/supporters.example.json")))
        XCTAssertEqual(example.entries.map(\.donatedOn), ["2026-11-30", "2026-11-29"])
        XCTAssertNil(example.entries[1].amountCents)
        XCTAssertEqual(example.entries[1].publicName, "匿名支持者")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload()) as? [String: Any])
        let entry = try XCTUnwrap((object["entries"] as? [[String: Any]])?.first)
        var older = entry
        older["id"] = UUID().uuidString
        older["donated_on"] = "2026-01-01"
        object["entries"] = [older, entry]
        let sorted = try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(sorted.entries.map(\.donatedOn), ["2026-11-30", "2026-01-01"])
        object["entries"] = [entry, entry]
        XCTAssertThrowsError(try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object)))
    }

    func testAutomaticTotalIgnoresLegacySummaryAndCalculatesProgress() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload()) as? [String: Any])
        let entry = try XCTUnwrap((object["entries"] as? [[String: Any]])?.first)
        let amounts = [2754, 1000, 1000, 500, 200, 666, 1888, 2000, 888, 1888, 1000, 1088, 1000, 500, 1000, 888, 1000]
        object["entries"] = amounts.map { amount in
            var copy = entry
            copy["id"] = UUID().uuidString
            copy["amount_cents"] = amount
            return copy
        }
        object["total_amount"] = 9999
        object["goal"] = 688
        object["notes"] = " 用于上架费用 "
        let summary = try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(summary.totalAmountText, "¥192.60")
        XCTAssertEqual(summary.goalText, "¥688.00")
        XCTAssertEqual(summary.notes, "用于上架费用")
        XCTAssertEqual(try XCTUnwrap(summary.progress), 192.60 / 688, accuracy: 0.000001)
        XCTAssertFalse(summary.goalReached)
        object["goal"] = 100
        let reached = try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(reached.progress, 1)
        XCTAssertTrue(reached.goalReached)
        object["goal"] = 0
        XCTAssertNil(try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object)).progress)
        object["entries"] = []
        XCTAssertEqual(try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object)).totalAmountText, "¥0.00")
        for invalidGoal in [-1.0, 1.234, 1000000001] {
            object["goal"] = invalidGoal
            XCTAssertThrowsError(try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object)))
        }
        let hidden = try SupporterFeed.decode(payload(amount: "null"))
        XCTAssertTrue(hidden.hasHiddenAmounts)
        XCTAssertEqual(hidden.totalAmountText, "¥0.00")
    }

    func testShortDateNormalizedAndImpossibleDatesRejected() throws {
        XCTAssertEqual(try SupporterFeed.decode(payload(date: "2026-12-1")).entries[0].donatedOn, "2026-12-01")
        for date in ["2026-2-30", "2026-13-1", "2026-0-1", "2026-1-0", "2026-001-01", "2026-1-1junk"] {
            XCTAssertThrowsError(try SupporterFeed.decode(payload(date: date)), date)
        }
    }

    func testLeanEntriesWithoutIDRankByAmountAndKeepDuplicateNicknames() throws {
        let data = Data("""
        {"schema_version":1,"entries":[
          {"nickname":"同名","amount_cents":500,"donated_on":"2026-12-01","message":""},
          {"nickname":"大额","amount_cents":2000,"donated_on":"2026-11-29"},
          {"nickname":"同名","amount_cents":500,"donated_on":"2026-11-30"},
          {"nickname":"隐藏","amount_cents":null,"donated_on":"2026-12-01"},
          {"nickname":"同名","amount_cents":500,"donated_on":"2026-12-01","message":""}]}
        """.utf8)
        let feed = try SupporterFeed.decode(data)
        XCTAssertEqual(feed.entries.map(\.nickname), ["大额", "同名", "同名", "同名", "隐藏"])
        XCTAssertEqual(feed.entries.map(\.amountCents), [2000, 500, 500, 500, nil])
        XCTAssertEqual(Set(feed.entries.map(\.id)).count, 5)
        XCTAssertEqual(feed.totalAmountText, "¥35.00")
    }

    func testOptionalMessageAndAnonymitySupportLeanAndLegacyFiles() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: payload(anonymous: true)) as? [String: Any])
        var entry = try XCTUnwrap((object["entries"] as? [[String: Any]])?.first)
        entry.removeValue(forKey: "message")
        entry.removeValue(forKey: "is_anonymous")
        object["entries"] = [entry]
        let lean = try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object)).entries[0]
        XCTAssertEqual(lean.message, "")
        XCTAssertFalse(lean.isAnonymous)
        XCTAssertEqual(lean.publicName, "支持者")
        entry["message"] = NSNull()
        entry["is_anonymous"] = NSNull()
        object["entries"] = [entry]
        XCTAssertNoThrow(try SupporterFeed.decode(JSONSerialization.data(withJSONObject: object)))
        let legacy = try SupporterFeed.decode(payload(anonymous: true)).entries[0]
        XCTAssertEqual(legacy.message, "谢谢")
        XCTAssertEqual(legacy.publicName, "匿名支持者")
    }

}
