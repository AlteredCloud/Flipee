import BackgroundTasks
import Observation
import UIKit
import UserNotifications

/// Looks at Vinted over and over, prices what is new, and keeps only what is worth buying.
@MainActor @Observable
final class Watcher {
    static let shared = Watcher()
    static let job = "com.flipee.app.look"

    private struct Saved: Codable { var hunts: [Hunt] = [], seen: [Int] = [], started: [UUID] = [], shipping = 6.0, wanted = false }

    private(set) var hunts: [Hunt] = []
    private(set) var on = false
    private(set) var status = ""
    private(set) var checked = 0
    private(set) var deals = 0
    /// What he expects to pay for shipping. Search results do not show it.
    var shipping = 6.0 { didSet { if shipping != oldValue { save() } } }

    @ObservationIgnored private var seen: [Int] = []
    @ObservationIgnored private var started: Set<UUID> = []
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var refusals = 0
    @ObservationIgnored private var limits = 0
    /// Set when Vinted says no, so turning watching off and on does not skip the wait.
    private(set) var notBefore = Date.distantPast
    /// He turned watching on and has not turned it off, even if iPhone closed the app since.
    @ObservationIgnored private var wanted = false
    private static let gap = 20.0

    private init() {
        guard let d = try? Data(contentsOf: Self.file), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        (hunts, seen, started) = (s.hunts, s.seen, Set(s.started))
        (shipping, wanted) = (s.shipping, s.wanted)
    }

    func keep(_ h: Hunt) {
        if let n = hunts.firstIndex(where: { $0.id == h.id }) { hunts[n] = h; started.remove(h.id) } else { hunts.append(h) }
        save()
        if !on { start() }
    }

    func remove(_ id: UUID) {
        hunts.removeAll { $0.id == id }
        if hunts.isEmpty { stop() }
        save()
    }

    func start() {
        guard !on, !hunts.isEmpty else { return }
        (on, checked, deals, refusals, limits, status) = (true, 0, 0, 0, 0, "Looking...")
        wanted = true
        save()
        // The phone would otherwise lock and stop the watching.
        UIApplication.shared.isIdleTimerDisabled = true
        loop = Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            while !Task.isCancelled {
                for h in hunts where !Task.isCancelled {
                    let wait = await look(h)
                    try? await Task.sleep(for: .seconds(wait * .random(in: 0.85...1.2)))
                }
            }
        }
    }

    func stop(_ why: String = "") {
        loop?.cancel()
        (loop, on, wanted, status) = (nil, false, false, why)
        save()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    #if DEBUG
        /// For screenshots. Shows a running watch without asking Vinted anything.
        func pretend() {
            hunts = [Hunt(words: "carhartt detroit jacket", most: 80), Hunt(words: "stussy hoodie", most: 40)]
            (on, checked, deals, status) = (true, 14, 1, "Last look at 10:35 AM.")
        }
    #endif

    /// Picks up where he left off when he opens the app again.
    func resume() { if wanted { start() } }

    private func remember(_ ids: [Int]) {
        let new = Set(ids)
        seen = Array((ids + seen.filter { !new.contains($0) }).prefix(4000))
        save()
    }

    private func forget(_ id: Int) {
        seen.removeAll { $0 == id }
        save()
    }

    /// One look at one search. Returns how long to wait before the next one.
    @discardableResult
    private func look(_ h: Hunt, atMost: Int = 48) async -> Double {
        if notBefore > Date() {
            status = "Vinted said to wait. Looking again at \(notBefore.formatted(date: .omitted, time: .shortened))."
            return notBefore.timeIntervalSinceNow + 1
        }
        let finds: [Find]
        do {
            finds = try await Vinted().newest(h)
            refusals = 0
        } catch Vinted.Trouble.refused(let wait, let what) {
            notBefore = Date(timeIntervalSinceNow: wait)
            refusals += 1
            if refusals >= 3 { stop("Vinted keeps saying no (\(what)), so watching is off. Use See newest on Vinted for now."); return 0 }
            status = "Vinted said no (\(what)). Looking again at \(notBefore.formatted(date: .omitted, time: .shortened))."
            return wait
        } catch Vinted.Trouble.changed {
            stop("Vinted changed how its search works. Flipee needs an update.")
            return 0
        } catch {
            status = "No connection. Trying again."
            return Self.gap
        }
        guard !Task.isCancelled else { return 0 }
        // Listings that fail his rules are done with. The rest stay new until they are priced.
        let new = finds.filter { !seen.contains($0.id) }
        var fresh = new.filter { h.whySkip($0) == nil }
        // The first look at a new search prices only the newest few, so he sees it work right away.
        if started.insert(h.id).inserted { fresh = Array(fresh.prefix(6)) }
        let keep = Set(fresh.map(\.id))
        remember(new.map(\.id).filter { !keep.contains($0) })
        for f in fresh.prefix(atMost) where !seen.contains(f.id) {
            status = "Pricing \(f.title)"
            remember([f.id])
            do {
                if let deal = try await Store.shared.price(f, shipping: shipping) { deals += 1; tell(deal) }
                limits = 0
            } catch CheckError.limit {
                forget(f.id)
                limits += 1
                // The first few are usually Google's limit per minute, not per day.
                if limits > 3 { stop("Google's free limit is used up for now, so watching is off."); return 0 }
                status = "Google asked for a short break."
                return 65
            } catch CheckError.badKey, CheckError.noKey {
                forget(f.id)
                stop("Your key stopped working. Add it again in Settings.")
                return 0
            } catch let e as CheckError where [.busy, .offline, .tooLong].contains(e) {
                forget(f.id) // Not priced yet, so it gets another try on the next look.
            } catch {}
            guard !Task.isCancelled else { return 0 }
            checked += 1
            try? await Task.sleep(for: .seconds(3))
        }
        status = "Last look at \(Date().formatted(date: .omitted, time: .shortened))."
        return Self.gap
    }

    // MARK: When the app is closed

    /// iPhone decides when, or if, this runs. It is a bonus, not live watching.
    func askForLater() {
        guard wanted else { return }
        let r = BGAppRefreshTaskRequest(identifier: Self.job)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    func lookOnce() async {
        guard wanted else { return }
        askForLater()
        for h in hunts where !Task.isCancelled { await look(h, atMost: 3) }
    }

    private func tell(_ i: Item) {
        guard let s = i.sums(Store.shared.rules) else { return }
        let c = UNMutableNotificationContent()
        c.title = "\(i.name) for \(usd(s.cost ?? 0))"
        c.body = s.win.map { "Resells around \(usd(s.range.typical)). You'd clear about \(usd($0))." } ?? ""
        c.sound = .default
        c.userInfo = ["id": i.id.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: i.id.uuidString, content: c, trigger: nil))
    }

    private static let file = URL.applicationSupportDirectory.appending(path: "watch.json")

    private func save() {
        guard let d = try? JSONEncoder().encode(Saved(hunts: hunts, seen: seen, started: Array(started), shipping: shipping, wanted: wanted)) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? d.write(to: Self.file, options: .atomic)
    }
}

/// Shows alerts while the app is open, and opens the right item when one is tapped.
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Alerts()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard let id = (r.notification.request.content.userInfo["id"] as? String).flatMap(UUID.init(uuidString:)) else { return }
        await MainActor.run { Store.shared.show(id) }
    }
}
