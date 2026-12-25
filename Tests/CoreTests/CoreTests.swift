import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Core

final class CoreTests: XCTestCase {
    let good = #"{"found":true,"name":"Stussy \#u{2014} 8 ball tee","detail":"M","condition":"good","ask":30,"shipping":null,"prices":{"new":{"low":60,"typical":75,"high":90},"good":{"low":70,"typical":40,"high":55},"worn":{"low":20,"typical":28,"high":35}},"best":["grailed","nope"],"speed":"fast","confidence":"low","warnings":["a","b","c"],"search":"stussy 8 ball","basis":"sold","sources":[{"title":"x","url":"https://e.com/a"},{"title":"bad","url":"javascript:alert(1)"}]}"#

    func sums(_ ask: Double?, ship: Double? = nil, shop: Shop? = nil, cond: Condition = .good, rules: Rules = Rules()) -> Sums {
        Sums(prices: Item.example.prices!, condition: cond, ask: ask, shipping: ship, picked: shop, best: [.grailed], rules: rules)
    }

    // Same numbers as the web version shows for the example jacket.
    func testMatchesWebVersion() {
        let s = Item.example.sums(Rules())!
        XCTAssertEqual(s.most, 71)
        XCTAssertEqual(s.verdict, .offer(60))
        XCTAssertEqual(s.why, "At $73 shipped you'd clear about $35 on Grailed. If it only sells at the low end, you'd clear about $11.")
        XCTAssertEqual(Shop.allCases.map { usd(Sums.keep($0, 125, Rules())) }, ["$107", "$119", "$108", "$99", "$124"])
    }

    func testVerdicts() {
        XCTAssertEqual(sums(71).verdict, .buy)
        XCTAssertEqual(sums(72).verdict, .offer(70))
        XCTAssertEqual(sums(400).verdict, .pass)
        XCTAssertEqual(sums(nil).verdict, .upTo(71))
        XCTAssertEqual(sums(0).verdict, .buy)
        var r = Rules(); r.minProfit = 500
        XCTAssertEqual(sums(1, rules: r).verdict, .pass)
        XCTAssertEqual(sums(nil, rules: r).why, "There is not enough profit in this one under your rules.")
        r = Rules(); r.shops = [.ebay]
        XCTAssertEqual(sums(10, shop: .vinted, rules: r).shop, .ebay)
        r.shops = []
        XCTAssertEqual(sums(10, rules: r).shops.count, 5)
    }

    func testNumbers() {
        XCTAssertEqual(usd(1234567), "$1,234,567"); XCTAssertEqual(usd(-5), "-$5"); XCTAssertEqual(usd(1000), "$1,000")
        XCTAssertEqual(parsePrice("$1,250.50"), 1250.5); XCTAssertEqual(parsePrice("12,50"), 12.5); XCTAssertEqual(parsePrice("1,250"), 1250)
        XCTAssertNil(parsePrice("")); XCTAssertNil(parsePrice("abc")); XCTAssertNil(parsePrice("1.2.3"))
    }

    func testLinks() {
        XCTAssertTrue(linkHasNoName("https://www.ebay.com/itm/12345"))
        XCTAssertFalse(linkHasNoName("https://www.vinted.com/items/99-nike-acg-fleece"))
        XCTAssertFalse(linkHasNoName("nike acg fleece"))
        var i = Item.example; i.search = "A&F tee + #1"
        XCTAssertEqual(i.links.count, 4)
        XCTAssertTrue(i.links[0].1.absoluteString.hasSuffix("_nkw=A%26F%20tee%20%2B%20%231"))
    }

    func testAnswerIsCleaned() throws {
        let a = try Answer(json: good)
        XCTAssertEqual(a.name, "Stussy, 8 ball tee")
        XCTAssertEqual(a.good, Range3(40, 55, 70))
        XCTAssertEqual(a.best, [.grailed]); XCTAssertEqual(a.warnings.count, 2)
        XCTAssertEqual(a.sources.map(\.url.absoluteString), ["https://e.com/a"]); XCTAssertEqual(a.basis, .sold)
        XCTAssertNil(a.shipping); XCTAssertThrowsError(try Answer(json: "nope"))
        var i = Item(); i.ask = 12; i.askSet = true
        try i.take(a)
        XCTAssertEqual(i.ask, 12, "keeps what he typed")
        XCTAssertThrowsError(try i.take(Answer(json: #"{"found":false}"#))) { XCTAssertEqual($0 as? CheckError, .nothing) }
        XCTAssertEqual(i.name, "Stussy, 8 ball tee")
        XCTAssertEqual(try JSONDecoder().decode(Item.self, from: JSONEncoder().encode(i)).name, i.name)
    }

    func testExpiryWarning() {
        let xml = "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>ExpirationDate</key><date>2026-12-31T12:00:00Z</date></dict></plist>"
        let end = installEnds(profile: Data([0x30, 0x82, 0xFF]) + Data(xml.utf8) + Data([0, 0xFE]))!
        XCTAssertEqual(end, ISO8601DateFormatter().date(from: "2026-12-31T12:00:00Z"))
        XCTAssertNil(installEnds(profile: Data("junk".utf8)))
        XCTAssertNil(refreshWarning(ends: nil))
        XCTAssertNil(refreshWarning(ends: end, now: end - 3 * 86400))
        XCTAssertTrue(refreshWarning(ends: end, now: end - 5 * 3600)!.contains("in about 5 hours"))
        XCTAssertTrue(refreshWarning(ends: end, now: end - 60)!.contains("very soon"))
    }

    func reply(_ stop: String, _ blocks: [[String: Any]], container: String? = nil) -> Data {
        var o: [String: Any] = ["stop_reason": stop, "content": blocks]
        if let container { o["container"] = ["id": container] }
        return try! JSONSerialization.data(withJSONObject: o)
    }

    func testQuickRequest() async throws {
        var seen: [String: Any] = [:], head: [String: String] = [:]
        let c = Claude(key: "k") { r in
            seen = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]; head = r.allHTTPHeaderFields!
            return (self.reply("end_turn", [["type": "thinking", "thinking": ""], ["type": "text", "text": self.good]]), 200)
        }
        let a = try await c.quick(images: [Data([1, 2])], text: "")
        XCTAssertTrue(a.found)
        XCTAssertEqual(seen["model"] as? String, "claude-haiku-5-5")
        XCTAssertEqual(head.first { $0.key.lowercased() == "x-api-key" }?.value, "k")
        XCTAssertNil(seen["tools"])
    }

    func testWebResumesAfterPause() async throws {
        var bodies: [[String: Any]] = []
        let c = Claude(key: "k") { r in
            bodies.append(try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any])
            return bodies.count == 1 ? (self.reply("pause_turn", [["type": "server_tool_use", "id": "s1"]], container: "c1"), 200)
                : (self.reply("end_turn", [["type": "text", "text": "Searching."], ["type": "text", "text": self.good]]), 200)
        }
        let a = try await c.web(images: [], item: .example)
        XCTAssertEqual(a.basis, .sold)
        XCTAssertEqual((bodies[1]["messages"] as! [Any]).count, 2)
        XCTAssertEqual(bodies[1]["container"] as? String, "c1")
    }

    func testProblems() async {
        func err(_ code: Int, _ msg: String = "", key: String = "k") async -> CheckError? {
            let c = Claude(key: key) { _ in (Data(#"{"error":{"message":"\#(msg)"}}"#.utf8), code) }
            do { _ = try await c.quick(images: [], text: "x"); return nil } catch { return error as? CheckError }
        }
        let got = [await err(401), await err(529), await err(400, "Your credit balance is too low"), await err(500), await err(200, key: "")]
        XCTAssertEqual(got, [.badKey, .busy, .noCredit, .other(500), .noKey])
        let off = Claude(key: "k") { _ in throw URLError(.notConnectedToInternet) }
        do { _ = try await off.quick(images: [], text: "x"); XCTFail() } catch { XCTAssertEqual(error as? CheckError, .offline) }
        for (stop, want) in [("refusal", CheckError.declined), ("max_tokens", .tooLong), ("schema_enforcement_failed", .other(3))] {
            let c = Claude(key: "k") { _ in (self.reply(stop, []), 200) }
            do { _ = try await c.quick(images: [], text: "x"); XCTFail() } catch { XCTAssertEqual(error as? CheckError, want) }
        }
    }
}
