import SafariServices
import SwiftUI

/// Real sold listings with the math right underneath, so he never leaves the app.
struct SoldView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var page: URL?
    @State private var sold: Double?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("What is it?", text: $search).submitLabel(.search).onSubmit(look)
                        .padding(.horizontal, 14).frame(height: 44).inset(14)
                    Button("Done") { dismiss() }.font(.body.weight(.semibold)).frame(minWidth: 56, minHeight: 44)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                if let page { SafariPage(url: page) { dismiss() }.id(page) } else { Spacer() }
                answer
            }
            .background(Color.paper)
            .toolbar(.hidden, for: .navigationBar)
        }
        .foregroundStyle(Color.ink).tint(Color.buy)
        .onAppear {
            let i = store.current
            search = i.search.isEmpty ? i.name : i.search
            sold = i.basis == .picked ? i.prices?[i.condition].typical : nil
            page = i.soldURL
        }
    }

    private var answer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let v = store.current.sums(store.rules)?.verdict {
                Text(v.text).font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(color(v)).contentTransition(.numericText())
            } else {
                Text("What did most of these sell for?").font(.headline)
            }
            HStack(spacing: 10) {
                PriceField(label: "Usually sells for", value: sold) { v in
                    sold = v
                    if let v { store.edit { $0.setSold(v) } }
                }
                PriceField(label: "Asking price", value: store.current.ask) { v in store.edit { $0.ask = v; $0.askSet = true } }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: store.current.prices)
    }

    private func look() {
        let words = searchWords(search)
        guard !words.isEmpty else { return }
        store.edit {
            $0.search = words
            if $0.name.isEmpty { $0.name = words }
        }
        page = store.current.soldURL
    }
}

private struct SafariPage: UIViewControllerRepresentable {
    var url: URL
    var close: () -> Void

    func makeCoordinator() -> Closer { Closer(close) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let c = SFSafariViewController.Configuration()
        c.barCollapsingEnabled = true
        let v = SFSafariViewController(url: url, configuration: c)
        v.delegate = context.coordinator
        return v
    }

    func updateUIViewController(_ v: SFSafariViewController, context: Context) {}

    /// Makes the page's own X close the whole sheet.
    final class Closer: NSObject, SFSafariViewControllerDelegate {
        private let close: () -> Void
        init(_ close: @escaping () -> Void) { self.close = close }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { close() }
    }
}
