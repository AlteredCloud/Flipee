import SwiftUI
import UIKit
import UserNotifications

@main
struct FlipeeApp: App {
    init() { UNUserNotificationCenter.current().delegate = Alerts.shared }

    var body: some Scene {
        WindowGroup {
            HomeView().environment(Store.shared)
            #if DEBUG
                .task { Demo.runIfAsked() }
            #endif
        }
        .backgroundTask(.appRefresh(Watcher.job)) { await Watcher.shared.lookOnce() }
    }
}

#if DEBUG
/// Checks a drawn listing at launch, so the build machine can test the whole path without a person.
@MainActor
enum Demo {
    static func runIfAsked() {
        if ProcessInfo.processInfo.arguments.contains("--watch") {
            Store.shared.pretendKey()
            Watcher.shared.keep(Hunt(words: "carhartt jacket", most: 80))
        }
        guard ProcessInfo.processInfo.arguments.contains("--demo") else { return }
        let rows: [(String, CGFloat, CGFloat)] = [("thriftking", 34, 120), ("Vintage Carhartt Detroit jacket brown", 46, 1300), ("$65.00", 60, 1380),
                                                  ("+ $8.50 shipping", 34, 1470), ("Size L, used good", 34, 1530), ("Buy now", 44, 1700)]
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 2000), format: f).jpegData(withCompressionQuality: 0.9) { c in
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 1000, height: 2000))
            UIColor.brown.setFill(); c.fill(CGRect(x: 0, y: 220, width: 1000, height: 1000))
            for (text, size, y) in rows { (text as NSString).draw(at: CGPoint(x: 40, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size)]) }
        }
        Store.shared.start(images: [picture], text: "")
        guard ProcessInfo.processInfo.arguments.contains("--answer") else { return }
        let range = { (a: Int, b: Int, c: Int) in "{\"low\":\(a),\"typical\":\(b),\"high\":\(c)}" }
        let json = """
        {"found":true,"name":"Carhartt Detroit jacket, brown","detail":"Size L, blanket lined","search":"Carhartt Detroit jacket brown L","condition":"good",
        "ask":65,"shipping":8.5,"speed":"fast","confidence":"high","best":["grailed","ebay"],"warnings":["Check the cuffs and collar for fraying"],
        "prices":{"new":\(range(150, 185, 230)),"good":\(range(95, 125, 165)),"worn":\(range(50, 70, 95))}}
        """
        Task {
            while Store.shared.current.busy { try? await Task.sleep(for: .seconds(0.5)) }
            Store.shared.pretendKey()
            if let a = try? Answer(json: json) { Store.shared.edit { try? $0.take(a); $0.problem = "" } }
        }
    }
}
#endif
