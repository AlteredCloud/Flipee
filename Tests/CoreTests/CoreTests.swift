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

    func lines(_ rows: [(String, Double)]) -> [TextLine] {
        rows.enumerated().map { TextLine(text: $0.element.0, top: 0.02 + Double($0.offset) * 0.03, height: $0.element.1) }
    }

    func testReadsScreenshots() {
        let depop = Listing(lines: lines([("9:41", 0.02), ("@thriftking", 0.015), ("Follow", 0.015), ("Vintage Carhartt Detroit jacket brown", 0.018),
            ("$65.00", 0.024), ("+ $8.50 shipping", 0.014), ("Size L Used, good", 0.014), ("Buy now", 0.018), ("You may also like $12.00", 0.014)]))
        XCTAssertEqual(depop, { var l = Listing(title: "Vintage Carhartt Detroit jacket brown"); l.ask = 65; l.shipping = 8.5; return l }())
        let ebay = Listing(lines: lines([("5G 88%", 0.02), ("Search for anything", 0.018), ("Nike ACG Fleece Pullover Mens Large", 0.022), ("Green Vintage 90s", 0.022),
            ("US $1,240.00", 0.03), ("or Best Offer", 0.014), ("Free delivery", 0.014), ("Retail $2,000.00", 0.014)]))
        XCTAssertEqual(ebay.title, "Nike ACG Fleece Pullover Mens Large Green Vintage 90s")
        XCTAssertEqual(ebay.ask, 1240); XCTAssertEqual(ebay.shipping, 0)
        let none = Listing(lines: lines([("9:41", 0.02), ("Buy now", 0.02), ("$5", 0.02)]))
        XCTAssertEqual(none.title, "")
        XCTAssertNil(Listing(lines: lines([("x", 0.01), ("Levis 501 jeans", 0.02), ("\u{20AC}40,00", 0.03)])).ask, "other currencies are left blank")
    }

    func testUpdates() async {
        XCTAssertTrue(Update.ready(Data(#"{"build":12,"sha256":"x"}"#.utf8), mine: 11))
        for old in [#"{"build":11}"#, #"{"build":3}"#, #"{"build":"99"}"#, "Not Found", ""] { XCTAssertFalse(Update.ready(Data(old.utf8), mine: 11), old) }
        let missing = await Update.check(mine: 1) { _ in (Data(#"{"build":9}"#.utf8), 404) }
        let offline = await Update.check(mine: 1) { _ in throw URLError(.notConnectedToInternet) }
        let found = await Update.check(mine: 1) { _ in (Data(#"{"build":9}"#.utf8), 200) }
        XCTAssertEqual([missing, offline, found], [false, false, true])
    }

    func testSearchWords() {
        XCTAssertEqual(searchWords("https://www.vinted.com/items/4938271650-nike-acg-fleece"), "nike acg fleece")
        XCTAssertEqual(searchWords("https://www.depop.com/products/thriftking-stussy-8-ball-tee/"), "thriftking stussy 8 ball tee")
        XCTAssertEqual(searchWords(" \u{1F525} Levi's 501 (W32) | rare!! "), "Levi's 501 W32 rare")
    }

    func testFindsKey() {
        let key = "AIza" + String(repeating: "x", count: 35)
        XCTAssertEqual(findKey(in: "yo heres the key: \(key)\npaste it in flipee"), key)
        XCTAssertEqual(findKey(in: " \(key)\n"), key)
        XCTAssertEqual(findKey(in: String(repeating: "k", count: 40)), String(repeating: "k", count: 40))
        XCTAssertNil(findKey(in: "https://www.vinted.com/items/123-jacket"))
        XCTAssertNil(findKey(in: "merry christmas"))
    }

    func testReadsListingPages() async {
        let html = """
        <html><head><meta property="og:title" content="Carhartt Detroit jacket &amp; hood"/><meta content='Size L, "good"' name="description">
        <meta property="og:image" content="https://images.vinted.net/a.jpg"><script>{"offers":{"price":"45.50"}}</script></head></html>
        """
        let page = Page(html: html)
        XCTAssertEqual(page?.text, "Carhartt Detroit jacket & hood\nPrice: 45.50 USD\nSize L, \"good\"")
        XCTAssertNil(Page(html: "<html><title>Just a moment...</title></html>"))
        XCTAssertEqual(Page.link(in: "Look: https://www.vinted.com/items/12-a?x=1 nice")?.host, "www.vinted.com")
        XCTAssertNil(Page.link(in: "https://example.com/items/1"))
        XCTAssertNil(Page.link(in: "http://www.vinted.com/items/12"))
        let url = URL(string: "https://www.vinted.com/items/12")!
        let got = await Page.read(url) { r in (r.url!.path == "/a.jpg" ? Data([1, 2]) : Data(html.utf8), 200) }
        XCTAssertEqual(got?.photo, Data([1, 2]))
        let blocked = await Page.read(url) { _ in (Data(html.utf8), 403) }
        XCTAssertNil(blocked)
    }

    private func row(_ id: Int, _ title: String, _ price: String, _ more: [String: Any] = [:]) -> [String: Any] {
        ["id": id, "title": title, "url": "/items/\(id)-x", "price": ["amount": price, "currency_code": "USD"]].merging(more) { $1 }
    }

    func testHuntRules() {
        let h = Hunt(words: "stussy", most: 50, brand: "Stussy", sizes: "L, XL")
        func why(_ t: String, _ p: String, _ m: [String: Any] = [:]) -> String? { h.whySkip(Find(row(1, t, p, m))!) }
        XCTAssertNil(why("Stüssy boxy hoodie", "30", ["brand_title": "Stüssy", "size_title": "L / US 12-14"]))
        XCTAssertNil(why("Hoodie", "30"))
        XCTAssertEqual(why("Kids' hoodie", "30"), "has kids")
        XCTAssertEqual(why("Empty shoe box only", "30"), "has box only")
        XCTAssertEqual(why("Hoodie", "49", ["total_item_price": ["amount": "52.10"]]), "over your price")
        XCTAssertEqual(why("Hoodie", "30", ["brand_title": "Nike"]), "brand is Nike")
        XCTAssertEqual(why("Hoodie", "30", ["size_title": "S"]), "size is S")
        XCTAssertEqual(why("Hoodie", "30", ["status": "Satisfactory"]), "condition is Satisfactory")
    }

    func testVintedSearch() async throws {
        let rows = [row(7, "Jacket", "45.5", ["service_fee": ["amount": 3], "photo": ["url": "https://images.vinted.net/a.jpg"]]),
                    row(8, "Ad", "10", ["content_source": "catalog_promoted_items"]), row(9, "Elsewhere", "10", ["url": "https://example.com/items/9"])]
        let body = try JSONSerialization.data(withJSONObject: ["items": rows])
        var asked: [String] = []
        var pass = false
        let v = Vinted(send: { r in
            asked.append(r.url!.host!)
            if r.url!.host == "www.vinted.com" { pass = true; return (Data(), 200, nil) }
            return (body, 200, nil)
        }, hasPass: { pass })
        let got = try await v.newest(Hunt(words: "detroit jacket", most: 60))
        XCTAssertEqual(asked, ["www.vinted.com", "api.vinted.com"], "gets a guest pass before searching")
        _ = try await v.newest(Hunt(words: "detroit jacket"))
        XCTAssertEqual(asked.count, 3, "and keeps it")
        XCTAssertEqual(Vinted.page(Hunt(words: "a b", most: 60)).absoluteString, "https://www.vinted.com/catalog?search_text=a%20b&order=newest_first&price_to=60&currency=USD")

        var tries = 0
        let old = Vinted(send: { r in
            if r.url!.host == "www.vinted.com" { return (Data(), 200, nil) }
            tries += 1
            return tries == 1 ? (Data(), 401, nil) : (body, 200, nil)
        }, hasPass: { true })
        let renewed = try await old.newest(Hunt(words: "x"))
        XCTAssertEqual(renewed.count, 1, "an expired pass is renewed once")
        XCTAssertEqual(got.map(\.id), [7])
        XCTAssertEqual(got[0].total, 48.5)
        XCTAssertEqual(got[0].url.absoluteString, "https://www.vinted.com/items/7-x")
        XCTAssertTrue(Vinted.address(Hunt(words: "a & b", most: 60)).absoluteString.contains("price_to=60"))

        func trouble(_ code: Int, _ wait: Double?) async -> Vinted.Trouble? {
            do { _ = try await Vinted(send: { _ in (Data("{}".utf8), code, wait) }, hasPass: { true }).newest(Hunt()); return nil } catch { return error as? Vinted.Trouble }
        }
        let slow = await trouble(429, 900), no = await trouble(403, nil), odd = await trouble(200, nil), down = await trouble(502, nil)
        XCTAssertEqual([slow, no, odd, down], [.refused(wait: 900, what: "search 429"), .refused(wait: 600, what: "search 403"), .changed, .offline])
        do { _ = try await Vinted(send: { _ in (Data(), 403, nil) }, hasPass: { false }).newest(Hunt()); XCTFail("should refuse") } catch { XCTAssertEqual(error as? Vinted.Trouble, .refused(wait: 600, what: "home 403")) }
    }

    func testSoldPriceHePicked() {
        var i = Item(); i.ask = 40
        i.setSold(100)
        XCTAssertEqual(i.sums(Rules())!.range, Range3(100, 100, 100)); XCTAssertEqual(i.basis, .picked)
        XCTAssertFalse(i.sums(Rules())!.why.contains("low end"))
        i.setSold(1); i.setSold(10); i.setSold(105)
        XCTAssertEqual(i.prices!.worn.typical, 105, "typing digit by digit does not drift")
        var e = Item.example; e.setSold(250)
        XCTAssertEqual(e.prices!.good, Range3(190, 250, 330)); XCTAssertEqual(e.prices!.new.typical, 370)
        e.setSold(0); XCTAssertEqual(e.prices!.good.typical, 250)
    }

    func testGemini() async throws {
        XCTAssertEqual([Helper(key: ""), Helper(key: "AIzaX"), Helper(key: "sk-ant-x")], [.none, .google, .claude])
        var models: [String] = []
        func reply(_ text: String, _ finish: String = "stop") -> Data {
            try! JSONSerialization.data(withJSONObject: ["choices": [["finish_reason": finish, "message": ["content": text]]]])
        }
        let g = Gemini(key: "k") { r in
            models.append((try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any])["model"] as! String)
            return models.count == 1 ? (Data("{}".utf8), 429) : (reply(self.good), 200)
        }
        let a = try await g.quick(images: [Data([1])], text: "")
        XCTAssertEqual(a.good, Range3(40, 55, 70)); XCTAssertEqual(models, Gemini.models)
        for (code, body, want) in [(400, "API_KEY_INVALID", CheckError.badKey), (429, "", .limit), (503, "", .busy), (500, "", .other(500))] {
            do { _ = try await Gemini(key: "k") { _ in (Data(body.utf8), code) }.quick(images: [], text: "x"); XCTFail() } catch { XCTAssertEqual(error as? CheckError, want) }
        }
        do { _ = try await Gemini(key: "k") { _ in (reply("", "content_filter"), 200) }.quick(images: [], text: "x"); XCTFail() } catch { XCTAssertEqual(error as? CheckError, .declined) }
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
