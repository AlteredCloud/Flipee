import Observation
import Photos
import Security
import UIKit

@MainActor @Observable
final class Store {
    static let shared = Store()

    private struct Saved: Codable { var items: [Item]; var rules: Rules }

    private(set) var items: [Item] = []
    var currentID: UUID?
    var rules = Rules() { didSet { if rules != oldValue { save() } } }
    var note = ""
    private(set) var helper: Helper
    /// Shows the sold listings for the current item.
    var showSold = false

    @ObservationIgnored private var photos: [UUID: [Data]] = [:]
    @ObservationIgnored private var work: [UUID: Task<Void, Never>] = [:]
    private var example = Item.example

    var current: Item { items.first { $0.id == currentID } ?? example }
    var showsExample: Bool { !items.contains { $0.id == currentID } }

    private init() {
        helper = Helper(key: Keychain.key)
        guard let d = try? Data(contentsOf: Self.file), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        items = s.items.map { old in
            var i = old
            if i.busy {
                i.stage = i.prices == nil && i.name.isEmpty ? .failed : .quick
                i.problem = "This check was interrupted."
            }
            return i
        }
        currentID = items.first?.id
        rules = s.rules // Last, because changing rules saves everything.
    }

    // MARK: Checking

    func start(images: [Data], text: String) {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))
        guard !images.isEmpty || !t.isEmpty else { note = "Add a screenshot or type a title first."; return }
        let i = add(images: images, text: t)
        check(i.id)
    }

    private func check(_ id: UUID) { run(id) { await self.quick(id); await self.webIfWanted(id) } }

    /// Used by the shortcut: one fast look only, because iOS gives shortcuts little time.
    func quickCheck(image: Data) async throws -> Item {
        guard helper != .none else { throw CheckError.noKey }
        guard let jpeg = await Photo.shrink(image) else { throw CheckError.nothing }
        let i = add(images: [jpeg], text: "")
        await quick(i.id)
        guard let done = items.first(where: { $0.id == i.id }), done.prices != nil else {
            throw lastError[i.id] ?? CheckError.nothing
        }
        return done
    }

    @ObservationIgnored private var noPagesUntil = Date.distantPast

    /// Prices something found on Vinted. Returns it only when it is worth buying, and saves only those.
    func price(_ f: Find, shipping: Double) async throws -> Item? {
        guard helper != .none else { throw CheckError.noKey }
        let key = Keychain.key
        var page: (page: Page, photo: Data?)?
        if noPagesUntil < Date() {
            page = await Page.read(f.url) { r in
                let got = try await Claude.overNetwork(r)
                // Vinted said no to opening listings, so use only the search results for a while.
                if [401, 403, 429].contains(got.1) { noPagesUntil = Date(timeIntervalSinceNow: 900) }
                return got
            }
        }
        var pic = page?.photo
        if pic == nil, let u = f.photo { pic = try? await URLSession.shared.data(from: u).0 }
        let jpeg: Data? = if let pic { await Photo.shrink(pic) } else { nil }
        let text = f.text + (page.map { "\n" + $0.page.about } ?? ""), pics = jpeg.map { [$0] } ?? []
        let a = try await helper == .claude ? Claude(key: key).quick(images: pics, text: text) : Gemini(key: key).quick(images: pics, text: text)
        guard !a.fake, a.confidence != "low" else { return nil }
        var i = Item()
        (i.text, i.link, i.ask, i.askSet, i.shipping, i.shippingSet, i.stage) = (text, f.url, f.total, true, shipping, true, .quick)
        try i.take(a)
        guard i.sums(rules)?.verdict == .buy else { return nil }
        i.thumb = jpeg.flatMap(Photo.thumb)
        photos[i.id] = pics
        insert(i)
        save()
        return i
    }

    func show(_ id: UUID) { if items.contains(where: { $0.id == id }) { currentID = id } }

    @ObservationIgnored private var lastError: [UUID: CheckError] = [:]

    func addPhotos(_ new: [Data]) {
        guard !showsExample, !new.isEmpty else { return }
        let id = current.id
        photos[id, default: []] += new
        check(id)
    }

    func again() {
        let i = current
        if i.prices != nil, helper == .claude { run(i.id) { await self.web(i.id) } }
        else if !i.text.isEmpty || photos[i.id]?.isEmpty == false { check(i.id) }
        else { note = "The photo is gone after closing the app. Add it again." }
    }

    private func add(images: [Data], text: String) -> Item {
        var i = Item()
        i.text = text
        i.thumb = images.first.flatMap(Photo.thumb)
        insert(i)
        photos[i.id] = images
        currentID = i.id
        note = ""
        save()
        return i
    }

    private func insert(_ i: Item) {
        items.insert(i, at: 0)
        for gone in items.dropFirst(50) { work[gone.id]?.cancel(); photos[gone.id] = nil }
        items = Array(items.prefix(50))
    }

    private func run(_ id: UUID, _ job: @escaping @MainActor () async -> Void) {
        work[id]?.cancel()
        // Lets a check finish if he switches back to the listing.
        let time = ExtraTime()
        work[id] = Task {
            await job()
            time.end()
        }
    }

    private func quick(_ id: UUID) async {
        change(id) { $0.stage = .reading; $0.problem = "" }
        await openLink(id)
        guard !Task.isCancelled, let i = items.first(where: { $0.id == id }) else { return }
        if photos[id]?.isEmpty != false, linkHasNoName(i.text) {
            change(id) { $0.stage = .failed; $0.problem = "That link would not open. Use a screenshot instead." }
            return
        }
        let key = Keychain.key, pics = photos[id] ?? []
        guard helper != .none else { await readOnPhone(i, because: nil); return }
        do {
            let a = try await helper == .claude ? Claude(key: key).quick(images: pics, text: i.text) : Gemini(key: key).quick(images: pics, text: i.text)
            guard !Task.isCancelled else { return }
            if a.fake {
                change(id) {
                    ($0.name, $0.detail, $0.prices, $0.stage) = (a.name, a.detail, nil, .failed)
                    $0.problem = "This looks fake, so skip it." + (a.warnings.first.map { " " + $0 + "." } ?? "")
                }
                save()
                return
            }
            try update(id) { try $0.take(a); $0.stage = .quick; $0.basis = .memory; $0.sources = [] }
        } catch let e as CheckError where e != .nothing {
            await readOnPhone(i, because: e)
        } catch { fail(id, error) }
        save()
    }

    /// Opens a pasted listing link once, for its photo, title and price.
    private func openLink(_ id: UUID) async {
        guard photos[id]?.isEmpty != false, let i = items.first(where: { $0.id == id }), let url = Page.link(in: i.text),
              let found = await Page.read(url), !Task.isCancelled else { return }
        if let d = found.photo, let j = await Photo.shrink(d) {
            photos[id] = [j]
            change(id) { $0.thumb = Photo.thumb(j) }
        }
        change(id) { $0.text = found.page.text }
    }

    /// The backup for when there is no AI. It finds the title and price, and he fills in what it sells for.
    private func readOnPhone(_ i: Item, because e: CheckError?) async {
        let pics = photos[i.id] ?? []
        let found = pics.isEmpty ? Listing(title: searchWords(i.text)) : await Reader.read(pics)
        guard !Task.isCancelled else { return }
        if let e { lastError[i.id] = e }
        let words = found.title.isEmpty ? i.search : found.title
        change(i.id) {
            guard !words.isEmpty else {
                $0.stage = .failed
                $0.problem = "Could not find a title in that picture. Type what the item is below."
                return
            }
            if $0.name.isEmpty { $0.name = words }
            if $0.search.isEmpty { $0.search = words }
            if !$0.askSet { $0.ask = found.ask ?? $0.ask }
            if !$0.shippingSet { $0.shipping = found.shipping ?? $0.shipping }
            $0.stage = .quick
            $0.problem = e?.say ?? ""
        }
        save()
    }

    private func webIfWanted(_ id: UUID) async {
        guard !Task.isCancelled, helper == .claude, rules.autoWeb, items.first(where: { $0.id == id })?.stage == .quick,
              items.first(where: { $0.id == id })?.prices != nil,
              items.first(where: { $0.id == id })?.problem.isEmpty == true else { return }
        await web(id)
    }

    private func web(_ id: UUID) async {
        guard let i = items.first(where: { $0.id == id }) else { return }
        guard webToday < rules.webPerDay else {
            change(id) { $0.problem = "That's today's limit for web checks. You can raise it in Settings." }
            return
        }
        webToday += 1
        change(id) { $0.stage = .web; $0.problem = "" }
        do {
            let a = try await Claude(key: Keychain.key).web(images: photos[id] ?? [], item: i)
            guard !Task.isCancelled else { return }
            try update(id) { try $0.take(a); $0.stage = .done; $0.basis = a.basis; $0.sources = a.sources }
        } catch { fail(id, error) }
        save()
    }

    private func fail(_ id: UUID, _ error: Error) {
        if error is CancellationError || Task.isCancelled { return }
        let e = error as? CheckError ?? .other(0)
        lastError[id] = e
        change(id) {
            $0.problem = e == .nothing && $0.prices != nil ? "The web check found nothing useful. The quick guess is still shown." : e.say
            $0.stage = $0.prices == nil ? .failed : .quick
        }
    }

    private var webToday: Int {
        get { UserDefaults.standard.string(forKey: "webDay") == Self.day ? UserDefaults.standard.integer(forKey: "webCount") : 0 }
        set { UserDefaults.standard.set(Self.day, forKey: "webDay"); UserDefaults.standard.set(newValue, forKey: "webCount") }
    }

    private static var day: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    // MARK: Changing and saving

    func edit(_ f: (inout Item) -> Void) {
        if let n = items.firstIndex(where: { $0.id == currentID }) { f(&items[n]); save() } else { f(&example) }
    }

    func clear() {
        work.values.forEach { $0.cancel() }
        (items, photos, work, currentID) = ([], [:], [:], nil)
        save()
    }

    /// Tests the key first, so he never ends up with one that does not work. Returns what went wrong, or nil.
    func addKey(from pasted: String) async -> String? {
        guard let k = findKey(in: pasted) else { return "No key in that. Copy the message with the key again." }
        do {
            if Helper(key: k) == .claude { try await Claude(key: k).testKey() } else { try await Gemini(key: k).testKey() }
        } catch { return error as? CheckError == .badKey ? "Google did not accept that key. Copy it again." : (error as? CheckError ?? .other(0)).say }
        setKey(k)
        if !showsExample, current.prices == nil { again() }
        return nil
    }

    #if DEBUG
        func pretendKey() { helper = .google }
    #endif

    func setKey(_ k: String) {
        Keychain.key = k.trimmingCharacters(in: .whitespacesAndNewlines)
        helper = Helper(key: Keychain.key)
    }

    private func change(_ id: UUID, _ f: (inout Item) -> Void) {
        if let n = items.firstIndex(where: { $0.id == id }) { f(&items[n]) }
    }

    private func update(_ id: UUID, _ f: (inout Item) throws -> Void) throws {
        if let n = items.firstIndex(where: { $0.id == id }) { try f(&items[n]) }
    }

    private static let file = URL.applicationSupportDirectory.appending(path: "flipee.json")

    private func save() {
        guard let d = try? JSONEncoder().encode(Saved(items: items, rules: rules)) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? d.write(to: Self.file, options: .atomic)
    }
}

@MainActor
private final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// The key lives in the iPhone's Keychain, on this phone only. It is never part of the app file.
enum Keychain {
    private static let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "flipee", kSecAttrAccount: "key"]

    static var key: String {
        get {
            var q = base, out: CFTypeRef?
            q[kSecReturnData] = true
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
            return String(decoding: d, as: UTF8.self)
        }
        set {
            SecItemDelete(base as CFDictionary)
            guard !newValue.isEmpty else { return }
            var q = base
            q[kSecValueData] = Data(newValue.utf8)
            q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }
}

enum Photo {
    /// Small enough to upload fast, big enough to read a listing.
    static func shrink(_ d: Data) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            UIImage(data: d).flatMap { fit($0, long: 1568) }?.jpegData(compressionQuality: 0.8)
        }.value
    }

    enum Last { case found(Data), none, notAllowed }

    static func lastScreenshot() async -> Last {
        let access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard access == .authorized || access == .limited else { return .notAllowed }
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        o.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        o.fetchLimit = 1
        guard let shot = PHAsset.fetchAssets(with: .image, options: o).firstObject else { return .none }
        let how = PHImageRequestOptions()
        how.isNetworkAccessAllowed = true
        how.deliveryMode = .highQualityFormat
        let d: Data? = await withCheckedContinuation { c in
            PHImageManager.default().requestImageDataAndOrientation(for: shot, options: how) { d, _, _, _ in c.resume(returning: d) }
        }
        guard let d, let j = await shrink(d) else { return .none }
        return .found(j)
    }

    static func thumb(_ d: Data) -> Data? {
        guard let i = UIImage(data: d) else { return nil }
        let side: CGFloat = 160, k = side / min(i.size.width, i.size.height)
        let s = CGSize(width: i.size.width * k, height: i.size.height * k)
        return renderer(CGSize(width: side, height: side)).jpegData(withCompressionQuality: 0.75) { _ in
            i.draw(in: CGRect(x: (side - s.width) / 2, y: (side - s.height) / 3, width: s.width, height: s.height))
        }
    }

    private static func fit(_ i: UIImage, long: CGFloat) -> UIImage? {
        let k = min(1, long / max(i.size.width * i.scale, i.size.height * i.scale))
        let s = CGSize(width: (i.size.width * i.scale * k).rounded(), height: (i.size.height * i.scale * k).rounded())
        guard s.width > 0, s.height > 0 else { return nil }
        return renderer(s).image { _ in i.draw(in: CGRect(origin: .zero, size: s)) }
    }

    private static func renderer(_ s: CGSize) -> UIGraphicsImageRenderer {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: s, format: f)
    }
}
