import Foundation

/// Apps he can sell on, with US seller fees for one item sold at price `p`.
/// From fee guides, December 2026. Not confirmed with each app.
enum Shop: String, CaseIterable, Codable, Identifiable {
    case ebay, depop, grailed, poshmark, vinted
    var id: String { rawValue }

    var name: String {
        switch self {
        case .ebay: "eBay"
        case .depop: "Depop"
        case .grailed: "Grailed"
        case .poshmark: "Poshmark"
        case .vinted: "Vinted"
        }
    }

    func fee(_ p: Double) -> Double {
        switch self {
        case .ebay: p * 0.136 + (p > 10 ? 0.40 : 0.30)
        case .depop: p * 0.033 + 0.45
        case .grailed: (p >= 120 ? p * 0.09 : max(p * 0.06, 1.99)) + p * 0.0349 + 0.49
        case .poshmark: p < 15 ? 2.95 : p * 0.20
        case .vinted: 0
        }
    }
}

enum Condition: String, CaseIterable, Codable, Identifiable {
    case new, good, worn
    var id: String { rawValue }
    var label: String {
        switch self {
        case .new: "New"
        case .good: "Used"
        case .worn: "Flawed"
        }
    }
}

struct Range3: Codable, Equatable {
    var low: Double, typical: Double, high: Double

    /// Sorts the three numbers. Nil unless all are real prices.
    init?(_ a: Double, _ b: Double, _ c: Double) {
        let v = [a, b, c].filter { $0.isFinite && $0 > 0 && $0 < 1_000_000 }.sorted()
        guard v.count == 3 else { return nil }
        (low, typical, high) = (v[0], v[1], v[2])
    }
}

struct Prices: Codable, Equatable {
    var new: Range3, good: Range3, worn: Range3
    subscript(c: Condition) -> Range3 {
        switch c {
        case .new: new
        case .good: good
        case .worn: worn
        }
    }
}

struct Rules: Codable, Equatable {
    var minProfit = 15.0
    var minReturn = 50.0
    var costPerSale = 1.0
    var shops = Shop.allCases
    var autoWeb = true
    var webPerDay = 25
    var hideTip = false
}

enum Verdict: Equatable {
    case buy, offer(Int), pass, upTo(Int)

    var text: String {
        switch self {
        case .buy: "Buy it"
        case .offer(let n): "Offer \(usd(Double(n)))"
        case .pass: "Pass"
        case .upTo(let n): "Up to \(usd(Double(n)))"
        }
    }
}

struct Sums: Equatable {
    var shops: [Shop], shop: Shop
    var range: Range3
    var most: Double
    var cost: Double?
    var verdict: Verdict
    var win: Double?, winLow: Double?

    init(prices: Prices, condition: Condition, ask: Double?, shipping: Double?, picked: Shop?, best: [Shop], rules: Rules) {
        let on = rules.shops.isEmpty ? Shop.allCases : rules.shops
        shops = on
        shop = picked.flatMap { on.contains($0) ? $0 : nil } ?? best.first(where: on.contains) ?? on[0]
        range = prices[condition]
        let kept = Sums.keep(shop, range.typical, rules)
        most = max(0, min(kept - rules.minProfit, kept / (1 + rules.minReturn / 100)).rounded(.down))
        let ship = shipping ?? 0
        cost = ask.map { $0 + ship }
        var bid = most - ship
        bid = bid >= 40 ? (bid / 5).rounded(.down) * 5 : bid.rounded(.down)
        if most <= 0 {
            verdict = .pass
        } else if let cost, let ask {
            if cost <= most { verdict = .buy }
            else if bid > 0, bid >= ask * 0.6 { verdict = .offer(Int(bid)) }
            else { verdict = .pass }
        } else {
            verdict = .upTo(Int(most))
        }
        win = cost.map { kept - $0 }
        winLow = cost.map { Sums.keep(shop, range.low, rules) - $0 }
    }

    static func keep(_ s: Shop, _ price: Double, _ r: Rules) -> Double { price - s.fee(price) - r.costPerSale }

    var why: String {
        guard let cost, let win, let winLow else {
            return most > 0 ? "Add the asking price for a yes or no." : "There is not enough profit in this one under your rules."
        }
        func gain(_ n: Double) -> String { n >= 0 ? "clear about \(usd(n))" : "lose about \(usd(-n))" }
        let main = "At \(usd(cost)) shipped you'd \(gain(win)) on \(shop.name)."
        return range.low == range.typical ? main : main + " If it only sells at the low end, you'd \(gain(winLow))."
    }
}

func usd(_ n: Double) -> String {
    let r = Int(n.rounded())
    var s = String(abs(r)), out = ""
    while s.count > 3 { out = "," + s.suffix(3) + out; s = String(s.dropLast(3)) }
    return (r < 0 ? "-$" : "$") + s + out
}

func parsePrice(_ s: String) -> Double? {
    let t = s.filter { $0.isNumber || $0 == "." || $0 == "," }
    // "12,50" is a decimal comma; "1,250" is a thousands comma.
    let commaDecimal = !t.contains(".") && t.split(separator: ",").count == 2 && (t.split(separator: ",").last?.count ?? 0) < 3
    let v = Double(commaDecimal ? t.replacingOccurrences(of: ",", with: ".") : t.replacingOccurrences(of: ",", with: ""))
    return v.flatMap { $0.isFinite && $0 < 1_000_000 ? $0 : nil }
}
