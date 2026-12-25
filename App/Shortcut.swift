import AppIntents
import SwiftUI
import UniformTypeIdentifiers

/// Lets a shortcut (Back Tap, Action button, Siri) price whatever is on screen without opening the app.
struct CheckScreenshot: AppIntent {
    static let title: LocalizedStringResource = "Check a screenshot"
    static let description = IntentDescription("Tells you the most you should pay for the clothing in a screenshot.")
    static let openAppWhenRun = false

    @Parameter(title: "Screenshot", supportedContentTypes: [.image], inputConnectionBehavior: .connectToPreviousIntentResult)
    var image: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Check \(\.$image)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        do {
            let item = try await Store.shared.quickCheck(image: image.data)
            let rules = Store.shared.rules
            guard let s = item.sums(rules) else { throw CheckError.nothing }
            return .result(dialog: "\(s.verdict.text). \(item.name).", view: Snippet(item: item, sums: s))
        } catch let e as CheckError {
            throw Trouble(text: e.say)
        }
    }

    struct Trouble: Error, CustomLocalizedStringResourceConvertible {
        var text: String
        var localizedStringResource: LocalizedStringResource { "\(text)" }
    }
}

struct Snippet: View {
    var item: Item, sums: Sums
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sums.verdict.text).font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(color(sums.verdict))
            Text(item.name).font(.headline)
            Text("Pay up to \(usd(sums.most)) shipped. Resells around \(usd(sums.range.typical)) on \(sums.shop.name).").font(.subheadline)
            Text("Quick guess\(item.confidence == "low" ? ", not sure of the exact item" : ""). Open Flipee for web prices.").font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding()
    }
}

struct FlipeeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckScreenshot(), phrases: ["Check a screenshot with \(.applicationName)"], shortTitle: "Check a screenshot", systemImageName: "tshirt.fill")
    }
}
