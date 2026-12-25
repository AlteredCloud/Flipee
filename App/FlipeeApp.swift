import SwiftUI
import UIKit

@main
struct FlipeeApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView().environment(Store.shared)
            #if DEBUG
                .task { Demo.runIfAsked() }
            #endif
        }
    }
}

#if DEBUG
/// Checks a drawn listing at launch, so the build machine can test the whole path without a person.
@MainActor
enum Demo {
    static func runIfAsked() {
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
        guard ProcessInfo.processInfo.arguments.contains("--sold") else { return }
        Task {
            try? await Task.sleep(for: .seconds(4))
            Store.shared.edit { $0.setSold(125) }
            Store.shared.showSold = false
        }
    }
}
#endif
