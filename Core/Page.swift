import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Finds a key inside whatever he pasted, even a whole chat message.
func findKey(in text: String) -> String? {
    let words = text.split { $0.isWhitespace || "\"'`<>()[],".contains($0) }.map(String.init)
    if let known = words.first(where: { $0.count > 20 && ($0.hasPrefix("AIza") || $0.hasPrefix("AQ.") || $0.hasPrefix("sk-ant-")) }) { return known }
    // Google may change how its keys look, so one long code on its own is worth testing.
    return words.count == 1 && words[0].count > 20 && !words[0].contains("/") ? words[0] : nil
}

/// What a listing's own web page says about it: the same details shown when a link is shared in a chat.
struct Page: Equatable {
    var title = "", about = "", price = "", image: URL?

    init?(html: String) {
        var tags: [String: String] = [:]
        for m in Page.all(#"<meta\s[^>]*>"#, html) {
            guard let k = Page.attribute("property", m) ?? Page.attribute("name", m), let v = Page.attribute("content", m), tags[k.lowercased()] == nil else { continue }
            tags[k.lowercased()] = Page.plain(v)
        }
        title = tags["og:title"] ?? ""
        about = String((tags["og:description"] ?? tags["description"] ?? "").prefix(1500))
        let amount = tags["product:price:amount"] ?? tags["og:price:amount"] ?? Page.all(#""price"\s*:\s*"?\d+(\.\d{1,2})?"#, html).first?.filter { $0.isNumber || $0 == "." } ?? ""
        price = amount.isEmpty ? "" : amount + " " + (tags["product:price:currency"] ?? tags["og:price:currency"] ?? "USD")
        image = tags["og:image"].flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        guard title.count > 3, !about.isEmpty || image != nil else { return nil }
    }

    var text: String { [title, price.isEmpty ? "" : "Price: " + price, about].filter { !$0.isEmpty }.joined(separator: "\n") }

    static let shops = ["vinted", "depop", "grailed", "poshmark", "ebay", "mercari"]

    /// The link inside a shared message, if it goes to an app we know.
    static func link(in text: String) -> URL? {
        for w in text.split(whereSeparator: \.isWhitespace) {
            guard let u = URL(string: String(w)), u.scheme == "https", let h = u.host?.lowercased() else { continue }
            if h.split(separator: ".").dropLast().contains(where: { shops.contains(String($0)) }) { return u }
        }
        return nil
    }

    static func read(_ url: URL, send: (URLRequest) async throws -> (Data, Int) = Claude.overNetwork) async -> (page: Page, photo: Data?)? {
        guard let (d, code) = try? await send(URLRequest(url: url, timeoutInterval: 8)), code == 200, d.count < 6_000_000,
              let page = Page(html: String(decoding: d, as: UTF8.self)) else { return nil }
        guard let i = page.image, let (photo, ok) = try? await send(URLRequest(url: i, timeoutInterval: 8)), ok == 200 else { return (page, nil) }
        return (page, photo)
    }

    private static func all(_ pattern: String, _ s: String) -> [String] {
        guard let r = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).prefix(200).compactMap { Range($0.range, in: s).map { String(s[$0]) } }
    }

    private static func attribute(_ name: String, _ tag: String) -> String? {
        guard let m = all("\\s\(name)\\s*=\\s*(\"[^\"]*\"|'[^']*')", tag).first, let q = m.firstIndex(where: { $0 == "\"" || $0 == "'" }) else { return nil }
        return String(m[m.index(after: q)...].dropLast())
    }

    private static func plain(_ s: String) -> String {
        [("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")]
            .reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
