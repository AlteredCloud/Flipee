import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One thing he wants found on Vinted.
struct Hunt: Codable, Identifiable, Equatable {
    var id = UUID()
    var words = ""
    var most: Double?
    var brand = ""
    var sizes = ""
    var skip = Hunt.usualSkips
    var flawedToo = false

    static let usualSkips = "kids, boys, girls, toddler, baby, box only, damaged, bundle, replica, costume"

    /// Why a listing is skipped before any AI looks at it. Nil means it passed. Missing details pass.
    func whySkip(_ f: Find) -> String? {
        if let w = Hunt.list(skip).first(where: { Hunt.has(f.title, $0) }) { return "has \(w)" }
        if let most, f.total > most { return "over your price" }
        let brands = Hunt.list(brand).map(Hunt.plain)
        if !brands.isEmpty, !f.brand.isEmpty, !brands.contains(Hunt.plain(f.brand)) { return "brand is \(f.brand)" }
        let wanted = Hunt.list(sizes).map(Hunt.plain)
        // Vinted writes sizes like "L / US 12-14".
        let has = f.size.split(separator: "/").map { Hunt.plain(String($0)) }
        if !wanted.isEmpty, !has.isEmpty, !has.contains(where: wanted.contains) { return "size is \(f.size)" }
        if !flawedToo, ["satisfactory", "not fully functional"].contains(Hunt.plain(f.condition)) { return "condition is \(f.condition)" }
        return nil
    }

    static func list(_ s: String) -> [String] { s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    /// Lowercase and no accents, so Stüssy and stussy match.
    static func plain(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")).trimmingCharacters(in: .whitespaces)
    }

    /// Whole words only, so "box" does not skip "boxy".
    static func has(_ text: String, _ word: String) -> Bool {
        let split = { (s: String) in plain(s).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") }
        return " \(split(text)) ".contains(" \(split(word)) ")
    }
}

/// A listing from Vinted's search results.
struct Find: Equatable {
    var id: Int, title: String, url: URL
    var total: Double // With Vinted's buyer fee when the results show it, before shipping
    var brand = "", size = "", condition = "", photo: URL?

    init?(_ o: [String: Any]) {
        func amount(_ v: Any?) -> Double? {
            let a = (v as? [String: Any])?["amount"] ?? v
            return (a as? NSNumber)?.doubleValue ?? (a as? String).flatMap(Double.init)
        }
        guard let title = o["title"] as? String, let link = o["url"] as? String,
              let url = URL(string: link, relativeTo: URL(string: "https://www.vinted.com"))?.absoluteURL, url.scheme == "https", url.host == "www.vinted.com",
              let id = (o["id"] as? NSNumber)?.intValue ?? (o["id"] as? String).flatMap(Int.init), let price = amount(o["price"]), price > 0 else { return nil }
        // Paid placements are not new listings.
        guard o["promoted"] as? Bool != true, (o["content_source"] as? String)?.contains("promoted") != true else { return nil }
        if let c = (o["price"] as? [String: Any])?["currency_code"] as? String, c != "USD" { return nil }
        (self.id, self.title, self.url) = (id, title.trimmingCharacters(in: .whitespacesAndNewlines), url)
        total = amount(o["total_item_price"]) ?? price + (amount(o["service_fee"]) ?? 0)
        brand = o["brand_title"] as? String ?? ""
        size = o["size_title"] as? String ?? ""
        condition = o["status"] as? String ?? ""
        let pic = o["photo"] as? [String: Any] ?? (o["photos"] as? [[String: Any]])?.first
        photo = ((pic?["full_size_url"] ?? pic?["url"]) as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
    }

    var text: String {
        [title, brand.isEmpty ? "" : "Brand: \(brand)", size.isEmpty ? "" : "Size: \(size)", condition.isEmpty ? "" : "Condition: \(condition)"].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// Reads Vinted's public search, without his login. When Vinted says no, it stops and waits.
struct Vinted {
    enum Trouble: Error, Equatable { case refused(wait: Double, what: String), offline, changed }

    /// Data, status code, and the seconds Vinted asked us to wait, if it did.
    var send: (URLRequest) async throws -> (Data, Int, Double?) = Vinted.overNetwork
    /// Whether Vinted has already handed this app a guest pass.
    var hasPass: () -> Bool = { Vinted.session.configuration.httpCookieStorage?.cookies?.contains { $0.name == "access_token_web" && ($0.expiresDate ?? .distantFuture) > Date() } ?? false }

    /// Its own cookies, kept apart from everything else on the phone.
    private static let session = URLSession(configuration: .ephemeral)

    static func overNetwork(_ r: URLRequest) async throws -> (Data, Int, Double?) {
        let (d, resp) = try await session.data(for: r)
        let h = resp as? HTTPURLResponse
        return (d, h?.statusCode ?? 0, h?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
    }

    func newest(_ h: Hunt) async throws -> [Find] {
        // Search needs the guest pass that the home page gives every visitor.
        let had = hasPass()
        if !had { try await visit() }
        var (d, code, wait) = try await get(Vinted.address(h))
        if code == 401, had, wait == nil {
            // The pass ran out. Get a new one, once.
            try await visit()
            (d, code, wait) = try await get(Vinted.address(h))
        }
        if [401, 403, 429].contains(code) { throw Trouble.refused(wait: max(60, wait ?? 600), what: "search \(code)") }
        guard code == 200, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let rows = o["items"] as? [[String: Any]] else {
            throw code >= 500 ? Trouble.offline : Trouble.changed
        }
        let finds = rows.compactMap(Find.init)
        if !rows.isEmpty, finds.isEmpty, !rows.contains(where: { $0["promoted"] as? Bool == true }) { throw Trouble.changed }
        return finds
    }

    private func visit() async throws {
        let (_, code, wait) = try await get(URL(string: "https://www.vinted.com/")!)
        if code >= 500 { throw Trouble.offline }
        guard code == 200 else { throw Trouble.refused(wait: max(60, wait ?? 600), what: "home \(code)") }
    }

    /// The same search on Vinted's own site, newest first, for him to look through himself.
    static func page(_ h: Hunt) -> URL {
        var c = URLComponents(string: "https://www.vinted.com/catalog")!
        c.queryItems = [URLQueryItem(name: "search_text", value: h.words), URLQueryItem(name: "order", value: "newest_first")]
            + (h.most.map { [URLQueryItem(name: "price_to", value: String(format: "%.0f", $0.rounded(.up))), URLQueryItem(name: "currency", value: "USD")] } ?? [])
        return c.url!
    }

    static func address(_ h: Hunt) -> URL {
        var c = URLComponents(string: "https://api.vinted.com/svc-catalogue/items")!
        c.queryItems = [URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "per_page", value: "48"), URLQueryItem(name: "search_text", value: h.words),
                        URLQueryItem(name: "order", value: "newest_first"), URLQueryItem(name: "currency", value: "USD")]
            + (h.most.map { [URLQueryItem(name: "price_to", value: String(format: "%.0f", $0.rounded(.up)))] } ?? [])
            + ["catalog", "brand", "status"].map { URLQueryItem(name: "attribute_ids[\($0)]", value: "") }
        return c.url!
    }

    private func get(_ u: URL) async throws -> (Data, Int, Double?) {
        var r = URLRequest(url: u, timeoutInterval: 15)
        r.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        if u.host == "api.vinted.com" {
            r.setValue("application/json", forHTTPHeaderField: "Accept")
            r.setValue("en-US", forHTTPHeaderField: "Locale")
        }
        do { return try await send(r) } catch { throw Trouble.offline }
    }
}
