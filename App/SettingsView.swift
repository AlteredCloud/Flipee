import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var result = ""
    @State private var testing = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    if store.helper == .none {
                        HStack {
                            Text(testing ? "Testing it..." : "Copy your key, then tap Paste")
                            Spacer()
                            KeyPaste(trouble: $result, testing: $testing)
                        }
                        Link("Get a free key from Google", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    } else {
                        Label(store.helper == .claude ? "Claude key saved" : "Google key saved", systemImage: "checkmark.circle.fill")
                        Button("Remove key", role: .destructive) { store.setKey(""); result = "" }
                    }
                    if !result.isEmpty { Text(result).font(.subheadline) }
                } header: { Text("Your key") } footer: {
                    Text("The key lets Flipee name the item and price it. Google's free plan has a daily limit, and Google can use what you send to improve its products. A paid Claude key works too, and also looks up sold prices. The key stays on this phone, and updates keep it.")
                }

                Section("Your rules") {
                    number("Least profit", "$", $store.rules.minProfit)
                    number("Least return", "%", $store.rules.minReturn)
                    number("Costs per sale", "$", $store.rules.costPerSale)
                }
                Section {
                    ForEach(Shop.allCases) { s in
                        Toggle(s.name, isOn: Binding(get: { store.rules.shops.contains(s) }, set: { on in
                            store.rules.shops = Shop.allCases.filter { $0 == s ? on : store.rules.shops.contains($0) }
                        }))
                    }
                } header: { Text("Apps you sell on") } footer: {
                    Text("US seller fees from fee guides, December 2026. Not confirmed with each app, and eBay's clothing rate is the least certain. Fees on shipping and tax are not included.")
                }
                if store.helper == .claude {
                    Section {
                        Toggle("Check web prices on every item", isOn: $store.rules.autoWeb)
                        Stepper("Up to \(store.rules.webPerDay) web checks a day", value: $store.rules.webPerDay, in: 0...200, step: 5)
                    } header: { Text("Web prices") }
                }
                Section {
                    Text("1. In the Shortcuts app, make a new shortcut.")
                    Text("2. Add the action Take Screenshot.")
                    Text("3. Add the Flipee action Check a screenshot.")
                    Text("4. In iPhone Settings, open Accessibility, Touch, Back Tap, and pick that shortcut.")
                } header: { Text("Price check from any app") } footer: { Text("Then tap the back of the phone on a listing and the answer shows on top of it. This one needs a key.") }
                Section { LabeledContent("Version", value: "\(Bundle.main.build)") }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Color.accent)
    }

    private func number(_ label: String, _ unit: String, _ value: Binding<Double>) -> some View {
        LabeledContent("\(label) (\(unit))") {
            TextField("0", value: value, format: .number.precision(.fractionLength(0...2))).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }
}
