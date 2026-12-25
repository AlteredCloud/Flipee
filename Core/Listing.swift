import Foundation

/// One line of text the phone found in a screenshot. `top` and `height` are shares of the picture's height.
struct TextLine: Equatable {
    var text: String, top: Double, height: Double
}

/// What the phone can work out by itself, with no AI.
struct Listing: Equatable {
    var title = "", ask: Double?, shipping: Double?

    init(title: String) { self.title = title }

    init(lines all: [TextLine]) {
        let lines = all.filter { $0.top > 0.045 }.sorted { $0.top < $1.top }
        var bestPrice = 0.0
        for l in lines {
            let t = l.text.lowercased()
            let aboutShipping = ["shipping", "postage", "delivery"].contains(where: t.contains)
            if aboutShipping, shipping == nil { shipping = t.contains("free") ? 0 : Listing.dollars(l.text) }
            if !aboutShipping, l.height > bestPrice * 1.15, let p = Listing.dollars(l.text),
               !["off", "save", "was ", "protection", "fee", "tax", "retail", "bundle", "similar"].contains(where: t.contains) {
                (ask, bestPrice) = (p, l.height)
            }
        }
        let tallest = lines.map(\.height).max() ?? 1
        let ranked = lines.enumerated().map { ($0.offset, Listing.score($0.element, tallest)) }.filter { $0.1 > 0 }
        guard let best = ranked.max(by: { $0.1 < $1.1 })?.0 else { return }
        var words = lines[best].text
        // A long title often wraps onto a second line of the same size right below.
        if best + 1 < lines.count {
            let a = lines[best], b = lines[best + 1]
            if abs(a.height - b.height) < a.height * 0.2, b.top - a.top < a.height * 2.2, Listing.score(b, tallest) > 0 { words += " " + b.text }
        }
        title = searchWords(words)
    }

    private static func dollars(_ s: String) -> Double? {
        guard let r = s.range(of: #"\$\s?\d[\d,]*(\.\d{1,2})?"#, options: .regularExpression) else { return nil }
        return parsePrice(String(s[r]))
    }

    private static let clothes: Set<String> = ["jacket", "coat", "hoodie", "sweater", "sweatshirt", "tee", "shirt", "tshirt", "polo", "jeans", "pants", "trousers",
        "shorts", "skirt", "dress", "shoes", "sneakers", "boots", "hat", "cap", "beanie", "bag", "vest", "fleece", "cardigan", "jersey", "crewneck", "parka",
        "windbreaker", "denim", "leather", "cargo", "vintage", "puffer", "flannel", "tracksuit", "zip", "top", "blazer", "belt", "scarf"]
    private static let brands: Set<String> = ["nike", "adidas", "carhartt", "stussy", "supreme", "levis", "levi", "ralph", "lauren", "patagonia", "arcteryx", "bape",
        "jordan", "gucci", "prada", "diesel", "dickies", "burberry", "champion", "tommy", "hilfiger", "oakley", "affliction", "harley", "lacoste", "timberland",
        "salomon", "balance", "moncler", "stone", "island", "essentials", "columbia", "wrangler", "corteiz", "evisu", "chrome", "hearts", "face", "asics"]
    private static let buttons = ["buy now", "buy it", "make offer", "make an offer", "add to", "message", "follow", "review", "seller", "description", "listed",
        "ago", "sign in", "search", "view all", "see all", "similar", "you may", "more from", "protection", "shipping", "delivery", "postage", "returns", "http",
        "www.", "sold by", "watching", "likes", "policy", "payment", "condition", "category", "ask a", "share", "report", "learn more", "pay in", "size guide", "@"]

    private static func score(_ l: TextLine, _ tallest: Double) -> Double {
        let t = l.text.lowercased()
        guard t.filter(\.isLetter).count >= 6, dollars(l.text) == nil, !buttons.contains(where: t.contains) else { return 0 }
        let w = t.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard w.count >= 2 else { return 0 }
        let known = w.filter { clothes.contains($0) || brands.contains($0) }.count
        // Long sentences are usually the description.
        return Double(min(w.count, 7)) * 0.4 + Double(min(known, 4)) * 2 + l.height / tallest * 2 - (w.count > 12 ? 3 : 0) - (known == 0 ? 1 : 0)
    }
}

/// Short, clean words for a sold listings search, from a title or a link.
func searchWords(_ text: String) -> String {
    var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !t.contains(where: \.isWhitespace), let u = URL(string: t), u.scheme?.hasPrefix("http") == true {
        t = u.path.split(separator: "/").map(String.init).max { $0.filter(\.isLetter).count < $1.filter(\.isLetter).count } ?? ""
        t = t.split { !$0.isLetter && !$0.isNumber }.filter { !($0.count > 5 && $0.allSatisfy(\.isNumber)) }.joined(separator: " ")
    }
    let keep = t.map { $0.isLetter || $0.isNumber || "&'./-".contains($0) ? $0 : " " }
    return String(keep).split(separator: " ").filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }.prefix(9).joined(separator: " ")
}
