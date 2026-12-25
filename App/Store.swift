import Observation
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
    private(set) var hasKey: Bool

    @ObservationIgnored private var photos: [UUID: [Data]] = [:]
    @ObservationIgnored private var work: [UUID: Task<Void, Never>] = [:]
    private var example = Item.example

    var current: Item { items.first { $0.id == currentID } ?? example }
    var showsExample: Bool { !items.contains { $0.id == currentID } }

    private init() {
        hasKey = !Keychain.key.isEmpty
        guard let d = try? Data(contentsOf: Self.file), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        items = s.items.map { old in
            var i = old
            if i.busy {
                i.stage = i.prices == nil ? .failed : .quick
                i.problem = i.prices == nil ? "This check was interrupted." : "The web check was interrupted."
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
        guard hasKey else { note = CheckError.noKey.say; return }
        if images.isEmpty, linkHasNoName(t) {
            note = "That link has no item name in it, and the app can't open links. Use a screenshot."
            return
        }
        let i = add(images: images, text: t)
        run(i.id) { await self.quick(i.id); await self.webIfWanted(i.id) }
    }

    /// Used by the shortcut: one fast look only, because iOS gives shortcuts little time.
    func quickCheck(image: Data) async throws -> Item {
        guard hasKey else { throw CheckError.noKey }
        guard let jpeg = await Photo.shrink(image) else { throw CheckError.nothing }
        let i = add(images: [jpeg], text: "")
        await quick(i.id)
        guard let done = items.first(where: { $0.id == i.id }), done.prices != nil else {
            throw lastError[i.id] ?? CheckError.nothing
        }
        return done
    }

    @ObservationIgnored private var lastError: [UUID: CheckError] = [:]

    func addPhotos(_ new: [Data]) {
        guard !showsExample, !new.isEmpty else { return }
        let id = current.id
        photos[id, default: []] += new
        run(id) { await self.quick(id); await self.webIfWanted(id) }
    }

    func again() {
        let i = current
        if i.prices != nil { run(i.id) { await self.web(i.id) } }
        else if !i.text.isEmpty || photos[i.id]?.isEmpty == false { run(i.id) { await self.quick(i.id); await self.webIfWanted(i.id) } }
        else { note = "The photo is gone after closing the app. Add it again." }
    }

    private func add(images: [Data], text: String) -> Item {
        var i = Item()
        i.text = text
        i.thumb = images.first.flatMap(Photo.thumb)
        items.insert(i, at: 0)
        for gone in items.dropFirst(50) { work[gone.id]?.cancel(); photos[gone.id] = nil }
        items = Array(items.prefix(50))
        photos[i.id] = images
        currentID = i.id
        note = ""
        save()
        return i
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
        guard let i = items.first(where: { $0.id == id }) else { return }
        do {
            let a = try await Claude(key: Keychain.key).quick(images: photos[id] ?? [], text: i.text)
            guard !Task.isCancelled else { return }
            try update(id) { try $0.take(a); $0.stage = .quick; $0.basis = .memory; $0.sources = [] }
        } catch { fail(id, error) }
        save()
    }

    private func webIfWanted(_ id: UUID) async {
        guard !Task.isCancelled, rules.autoWeb, items.first(where: { $0.id == id })?.stage == .quick,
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

    func setKey(_ k: String) {
        Keychain.key = k.trimmingCharacters(in: .whitespacesAndNewlines)
        hasKey = !Keychain.key.isEmpty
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
    private static let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "flipee", kSecAttrAccount: "claude"]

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
