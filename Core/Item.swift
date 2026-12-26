import Foundation

struct Source: Codable, Equatable, Hashable {
    var title: String
    var url: URL
}

struct Item: Codable, Identifiable, Equatable {
    enum Stage: String, Codable { case reading, web, quick, done, failed }
    enum Basis: String, Codable { case sold, asking, memory, picked, example }

    var id = UUID()
    var added = Date()
    var text = ""
    var thumb: Data?
    var name = "", detail = "", search = ""
    var condition = Condition.good, conditionSet = false
    var ask: Double?, askSet = false
    var shipping: Double?, shippingSet = false
    var prices: Prices?
    var shop: Shop?
    var best: [Shop] = []
    var speed = "", confidence = ""
    var warnings: [String] = []
    var sources: [Source] = []
    var basis = Basis.memory
    var stage = Stage.reading
    var problem = ""
    /// Set when Flipee found this on Vinted by itself.
    var link: URL?

    func sums(_ rules: Rules) -> Sums? {
        prices.map { Sums(prices: $0, condition: condition, ask: ask, shipping: shipping, picked: shop, best: best, rules: rules) }
    }

    var busy: Bool { stage == .reading || stage == .web }

    var status: String {
        if !problem.isEmpty { return problem }
        let base: String
        switch stage {
        case .reading: return "Reading it..."
        case .web: return "Quick guess shown. Checking web prices now..."
        case .failed: return "Try again, or type the title instead."
        case .quick where prices == nil: return "Type what it usually sells for to get an answer."
        case .quick: base = "Quick guess. Check sold prices before spending much."
        case .done:
            switch basis {
            case .sold: base = "Based on sold prices found on the web."
            case .asking: base = "Based on asking prices, adjusted down. Few sold prices turned up."
            case .memory: base = "The web had little on this one, so treat it as a rough guess."
            case .picked: return "Based on the sold price you entered."
            case .example: return "Made-up numbers. Check a screenshot to see a real one."
            }
        }
        return confidence == "low" ? base + " Not sure this is the exact item, so a tag photo would help." : base
    }

    /// Puts an answer onto the item without undoing anything he changed by hand.
    mutating func take(_ a: Answer) throws {
        guard a.found, let good = a.good else { throw CheckError.nothing }
        prices = Prices(new: a.new ?? good, good: good, worn: a.worn ?? good)
        name = a.name.isEmpty ? (name.isEmpty ? "Item" : name) : a.name
        detail = a.detail
        search = a.search.isEmpty ? name : a.search
        if !conditionSet { condition = a.condition }
        if !askSet, let v = a.ask { ask = v }
        if !shippingSet, let v = a.shipping { shipping = v }
        best = a.best
        speed = a.speed
        confidence = a.confidence
        warnings = a.warnings
    }

    /// Uses a real sold price he picked. Other conditions keep their distance from it.
    mutating func setSold(_ v: Double) {
        guard v > 0 else { return }
        if let p = prices, basis != .picked || p.good != p.worn {
            let k = v / p[condition].typical
            func scaled(_ r: Range3) -> Range3 { Range3(r.low * k, r.typical * k, r.high * k) ?? r }
            prices = Prices(new: scaled(p.new), good: scaled(p.good), worn: scaled(p.worn))
        } else if let one = Range3(v, v, v) {
            prices = Prices(new: one, good: one, worn: one)
        }
        (basis, stage, problem, sources) = (.picked, .done, "", [])
    }

    var soldURL: URL? { links.first?.1 }

    var links: [(String, URL)] {
        var ok = CharacterSet.urlQueryAllowed
        ok.remove(charactersIn: "&+=?#")
        let q = (search.isEmpty ? name : search).addingPercentEncoding(withAllowedCharacters: ok) ?? ""
        return [("eBay sold", "https://www.ebay.com/sch/i.html?LH_Sold=1&LH_Complete=1&_nkw="),
                ("Poshmark sold", "https://poshmark.com/search?availability=sold_out&query="),
                ("Depop", "https://www.depop.com/search/?q="),
                ("Vinted", "https://www.vinted.com/catalog?search_text=")]
            .compactMap { n, u in URL(string: u + q).map { (n, $0) } }
    }

    static let example: Item = {
        var i = Item()
        i.id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        i.name = "Carhartt Detroit jacket, blanket lined"
        i.detail = "Example, size L"
        i.search = "Carhartt Detroit jacket blanket lined"
        i.ask = 65
        i.shipping = 8
        i.prices = Prices(new: Range3(150, 185, 230)!, good: Range3(95, 125, 165)!, worn: Range3(50, 70, 95)!)
        i.best = [.grailed, .ebay, .depop]
        i.speed = "fast"
        i.confidence = "medium"
        i.warnings = ["Check the cuffs and collar for fraying"]
        i.basis = .example
        i.stage = .done
        return i
    }()
}

/// True when a bare link gives Claude nothing to go on, like an eBay item number.
func linkHasNoName(_ text: String) -> Bool {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.contains(where: \.isWhitespace), let u = URL(string: t), u.scheme?.hasPrefix("http") == true else { return false }
    let skip: Set<String> = ["itm", "item", "items", "listing", "listings", "product", "products", "www", "share"]
    let words = u.path.lowercased().split { !$0.isLetter }.filter { $0.count >= 3 && !skip.contains(String($0)) }
    return words.count < 2
}
