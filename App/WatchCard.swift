import SwiftUI

struct WatchCard: View {
    private let watcher = Watcher.shared
    @State private var editing: Hunt?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(watcher.on ? "Watching Vinted" : "Watch Vinted").font(.title2.weight(.bold))
                Spacer()
                if watcher.on { ProgressView().controlSize(.small) }
                if !watcher.hunts.isEmpty {
                    Toggle("Watch Vinted", isOn: Binding(get: { watcher.on }, set: { $0 ? watcher.start() : watcher.stop() })).labelsHidden().tint(Color.accent)
                }
            }
            if watcher.hunts.isEmpty {
                Text("Say what you flip. Flipee checks new listings, prices them and shows you the ones worth buying.").foregroundStyle(Color.soft)
            }
            ForEach(watcher.hunts) { h in
                Button { editing = h } label: {
                    HStack {
                        Text(h.words).fontWeight(.medium).lineLimit(1)
                        Spacer()
                        if let m = h.most { Text("up to \(usd(m))").foregroundStyle(Color.soft) }
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.soft)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 46).inset(15).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button(watcher.hunts.isEmpty ? "Add what to look for" : "Add another") { editing = Hunt() }.buttonStyle(SoftButton(strong: watcher.hunts.isEmpty))
            if !watcher.status.isEmpty {
                Text(watcher.on ? "\(watcher.status) Priced \(watcher.checked), found \(watcher.deals) worth buying." : watcher.status).font(.subheadline).foregroundStyle(Color.soft)
            }
            if watcher.notBefore > Date(), let h = watcher.hunts.first {
                Link(destination: Vinted.page(h)) { Text("See newest on Vinted") }.buttonStyle(SoftButton(strong: true))
                Text("Screenshot anything good, then tap Check my last screenshot.").font(.subheadline).foregroundStyle(Color.soft)
            }
            if watcher.on { Text("Keep Flipee open for live alerts. The screen stays on.").font(.footnote).foregroundStyle(Color.soft) }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glass()
        .sheet(item: $editing) { HuntForm(hunt: $0) }
    }
}

private struct HuntForm: View {
    @Environment(\.dismiss) private var dismiss
    @State var hunt: Hunt
    @State private var shipping = Watcher.shared.shipping
    private var known: Bool { Watcher.shared.hunts.contains { $0.id == hunt.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("carhartt detroit jacket", text: $hunt.words)
                    LabeledContent("Most to pay ($)") { TextField("Any", value: $hunt.most, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                } header: { Text("What to look for") }
                Section {
                    TextField("Brands, like Carhartt, Stussy", text: $hunt.brand)
                    TextField("Sizes, like M, L, XL", text: $hunt.sizes)
                    TextField("Skip listings with these words", text: $hunt.skip, axis: .vertical)
                    Toggle("Include flawed items", isOn: $hunt.flawedToo)
                } header: { Text("Narrow it down (optional)") } footer: { Text("Put a comma between each one.") }
                Section { LabeledContent("Shipping to you ($)") { TextField("6", value: $shipping, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) } }
                    footer: { Text("Your best guess. Vinted's search does not show it.") }
                if known { Button("Delete this search", role: .destructive) { Watcher.shared.remove(hunt.id); dismiss() } }
            }
            .navigationTitle(known ? "Edit search" : "New search").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Watcher.shared.shipping = max(0, shipping)
                        Watcher.shared.keep(hunt)
                        dismiss()
                    }
                    .disabled(hunt.words.trimmingCharacters(in: .whitespaces).count < 3)
                }
            }
        }
        .tint(Color.accent)
    }
}
