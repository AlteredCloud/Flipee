import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension Bundle {
    var build: Int { Int(infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }
}

struct HomeView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var settings = false
    @State private var update = false
    private static let ends = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
        .flatMap { try? Data(contentsOf: $0) }.flatMap(installEnds)

    var body: some View {
        // The Done button above the number pad only shows inside a NavigationStack.
        NavigationStack { page.toolbar(.hidden, for: .navigationBar) }
            .foregroundStyle(Color.ink)
            .tint(Color.buy)
            .sheet(isPresented: $settings) { SettingsView() }
            .task(id: phase) { if phase == .active, !update { update = await Update.check(mine: Bundle.main.build) } }
            .sheet(isPresented: Bindable(store).showSold) { SoldView() }
    }

    private var page: some View {
        ZStack {
            Backdrop()
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 14) {
                        HStack {
                            Text("Flipee").font(.title2.weight(.bold))
                            Spacer()
                            Button { settings = true } label: { Image(systemName: "slider.horizontal.3").font(.title3.weight(.semibold)).frame(width: 46, height: 46) }
                                .accessibilityLabel("Settings")
                        }
                        .padding(.leading, 20).padding(.trailing, 6).padding(.vertical, 5)
                        .glass(28).id("top")

                        if let warning = refreshWarning(ends: Self.ends) {
                            Label(warning, systemImage: "clock.badge.exclamationmark").font(.subheadline.weight(.semibold))
                                .padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(22)
                        } else if update {
                            Label("There's a new Flipee. Plug into your PC and open Refresh Flipee to get it.", systemImage: "arrow.down.circle").font(.subheadline.weight(.semibold))
                                .padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(22)
                        }
                        if store.helper == .none { KeyCard() }
                        if !store.showsExample { ResultCard(item: store.current).id(store.current.id) } else if store.helper != .none { StartCard() }
                        if !store.items.isEmpty { RecentCard() }
                    }
                    .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 20)
                    .frame(maxWidth: 640).frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: store.currentID) { withAnimation { scroll.scrollTo("top", anchor: .top) } }
            }
        }
        .safeAreaInset(edge: .bottom) { Dock() }
    }
}

/// The one thing Flipee needs. It stays at the top until it is done.
struct KeyCard: View {
    @Environment(Store.self) private var store
    @State private var trouble = ""
    @State private var testing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste your key to start").font(.title2.weight(.bold))
            Text("Copy the message with the Google key in it, then tap Paste. You only do this once.").foregroundStyle(Color.soft)
            KeyPaste(trouble: $trouble, testing: $testing)
            if testing { Label("Testing it...", systemImage: "hourglass").font(.subheadline) }
            if !trouble.isEmpty { Text(trouble).font(.subheadline.weight(.semibold)).foregroundStyle(Color.pass) }
            Link("I don't have one. Get a free key from Google.", destination: URL(string: "https://aistudio.google.com/apikey")!).font(.subheadline).underline()
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glass()
    }
}

struct KeyPaste: View {
    @Environment(Store.self) private var store
    @Binding var trouble: String
    @Binding var testing: Bool

    var body: some View {
        PasteButton(payloadType: String.self) { found in
            Task { @MainActor in
                testing = true
                trouble = await store.addKey(from: found.joined(separator: " ")) ?? ""
                testing = false
            }
        }
        .buttonBorderShape(.capsule).controlSize(.large).tint(Color.accent).disabled(testing)
    }
}

/// Shown before the first check.
private struct StartCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Should you buy it?").font(.title2.weight(.bold))
            Text("Screenshot a listing, come back here and tap the big button. Copied links work too.").foregroundStyle(Color.soft)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glass()
    }
}

// MARK: The answer

struct ResultCard: View {
    @Environment(Store.self) private var store
    @State private var tagPhotos: [PhotosPickerItem] = []
    @State private var copied = false
    @State private var more = false
    var item: Item

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading
            if let s = item.sums(store.rules) { answer(s) } else if !item.busy, !item.name.isEmpty { asks }
            if case .offer(let n)? = item.sums(store.rules)?.verdict { copyButton(n) }
            statusLine
            if item.stage == .failed || (item.prices == nil && !item.busy && store.helper != .none) { Button("Try again") { store.again() }.buttonStyle(SoftButton()) }
            if item.prices != nil, !item.busy { extras }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glass()
        .animation(.snappy, value: item)
        .sensoryFeedback(.success, trigger: item.stage) { (old: Item.Stage, new: Item.Stage) in old == .reading && (new == .quick || new == .web) }
        .onChange(of: tagPhotos) { _, picked in addTag(picked) }
    }

    private var heading: some View {
        HStack(spacing: 14) {
            Thumb(item: item, side: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.weight(.bold))
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(Color.soft) }
            }
        }
    }

    @ViewBuilder private func answer(_ s: Sums) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(s.verdict.text).font(.system(size: 50, weight: .bold, design: .rounded)).foregroundStyle(color(s.verdict))
                .lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(s.why)
        }
        asks
        if !item.warnings.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(item.warnings, id: \.self) { Label($0, systemImage: "eye").font(.subheadline) }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).inset()
        }
    }

    /// The numbers he can fix by hand. The answer changes as he types.
    @ViewBuilder private var asks: some View {
        HStack(spacing: 10) {
            PriceField(label: "Asking price", value: item.ask) { v in store.edit { $0.ask = v; $0.askSet = true } }
            PriceField(label: "Shipping", value: item.shipping) { v in store.edit { $0.shipping = v; $0.shippingSet = true } }
            PriceField(label: "Resells for", value: item.prices?[item.condition].typical.rounded()) { v in if let v { store.edit { $0.setSold(v) } } }
        }
        if item.prices != nil {
            Picker("Condition", selection: condition) {
                ForEach(Condition.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        } else {
            Button("Look up sold prices on eBay") { store.showSold = true }.buttonStyle(SoftButton())
        }
    }

    private var condition: Binding<Condition> {
        Binding(get: { item.condition }, set: { v in store.edit { $0.condition = v; $0.conditionSet = true } })
    }

    private var statusLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if item.busy { ProgressView().controlSize(.small) }
            Text(item.status).font(.subheadline).foregroundStyle(Color.soft)
        }
    }

    @ViewBuilder private var actions: some View {
        if store.helper != .none {
            HStack(spacing: 8) {
                Button(againLabel) { store.again() }.buttonStyle(SoftButton())
                PhotosPicker(selection: $tagPhotos, maxSelectionCount: 3, matching: .images) { Text("Add tag photo") }.buttonStyle(SoftButton())
            }
        }
    }

    @ViewBuilder private var extras: some View {
        Button { withAnimation(.snappy) { more.toggle() } } label: {
            HStack { Text(more ? "Less" : "More"); Spacer(); Image(systemName: more ? "chevron.up" : "chevron.down") }
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if more {
            if let s = item.sums(store.rules) { Rail(sums: s) }
            Button("Look up sold prices on eBay") { store.showSold = true }.buttonStyle(SoftButton())
            actions
            ShopCard(item: item)
            ListingsCard(item: item)
        }
    }

    private var againLabel: String {
        switch item.stage {
        case .failed: "Try again"
        case .quick where store.helper == .claude && item.prices != nil: "Check web"
        default: "Check again"
        }
    }

    private func copyButton(_ n: Int) -> some View {
        Button(copied ? "Copied" : "Copy offer message") {
            UIPasteboard.general.string = "Hey! Would you take $\(n) for this? I can pay right now."
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
        }
        .buttonStyle(SoftButton())
    }

    private func addTag(_ picked: [PhotosPickerItem]) {
        guard !picked.isEmpty else { return }
        tagPhotos = []
        Task { store.addPhotos(await load(picked)) }
    }

    private var title: String { item.name.isEmpty ? (item.stage == .failed ? "Could not check this one" : "Reading the listing") : item.name }
    private var detail: String {
        [item.detail, ["fast": "Sells fast", "steady": "Sells steadily", "slow": "Slow seller"][item.speed] ?? ""].filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

func color(_ v: Verdict) -> Color {
    switch v {
    case .buy: .buy
    case .offer: .offer
    case .pass: .pass
    case .upTo: .ink
    }
}

func load(_ picked: [PhotosPickerItem]) async -> [Data] {
    var out: [Data] = []
    for p in picked {
        if let d = try? await p.loadTransferable(type: Data.self), let j = await Photo.shrink(d) { out.append(j) }
    }
    return out
}

struct Thumb: View {
    var item: Item, side: CGFloat
    var body: some View {
        Group {
            if let d = item.thumb, let i = UIImage(data: d) { Image(uiImage: i).resizable().scaledToFill() }
            else { ZStack { Color.accent; Image(systemName: "hanger").font(.system(size: side * 0.4)).foregroundStyle(.white) } }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.26, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Where his cost and his limit sit against what it resells for.
struct Rail: View {
    var sums: Sums

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in bar(g.size.width) }
            .frame(height: 126)
            Text(sums.range.low == sums.range.high ? "Sells for around \(usd(sums.range.typical))." : "Resells for \(usd(sums.range.low)) to \(usd(sums.range.high)), usually around \(usd(sums.range.typical)) (orange bar).")
                .font(.subheadline).foregroundStyle(Color.soft)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Most to pay \(usd(sums.most)). Resells for \(usd(sums.range.low)) to \(usd(sums.range.high)).")
    }

    private func bar(_ w: CGFloat) -> some View {
        let r = sums.range
        let top = max(r.high, sums.cost ?? 0, sums.most) * 1.06
        let low = w * CGFloat(r.low / top), high = w * CGFloat(r.high / top)
        let typical = w * CGFloat(r.typical / top), most = w * CGFloat(sums.most / top)
        return ZStack(alignment: .topLeading) {
            Capsule().fill(Color.primary.opacity(0.15)).frame(height: 12).offset(y: 56)
            Capsule().fill(Color.accent).frame(width: high - low, height: 12).offset(x: low, y: 56)
            Capsule().fill(Color.ink).frame(width: 4, height: 22).offset(x: typical - 2, y: 51)
            if let c = sums.cost {
                pin(w * CGFloat(c / top), y: 42)
                tag("Costs you", c, w * CGFloat(c / top), w, y: 21, strong: false)
            }
            pin(most, y: 66)
            tag("Max, shipped", sums.most, most, w, y: 103, strong: true)
        }
    }

    private func pin(_ x: CGFloat, y: CGFloat) -> some View { Rectangle().fill(Color.ink).frame(width: 2, height: 16).offset(x: x - 1, y: y) }

    private func tag(_ label: String, _ n: Double, _ x: CGFloat, _ w: CGFloat, y: CGFloat, strong: Bool) -> some View {
        VStack(spacing: 0) {
            Text(label).font(.system(size: 13))
            Text(usd(n)).font(.system(size: 18, weight: .bold, design: .rounded))
        }
        .foregroundStyle(strong ? Color.paper : Color.ink)
        .frame(width: 98, height: 42)
        .background(strong ? Color.ink : Color.paper, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .position(x: min(max(x, 49), max(49, w - 49)), y: y)
    }
}

struct PriceField: View {
    var label: String, value: Double?, set: (Double?) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(Color.soft)
            HStack(spacing: 4) {
                Text("$")
                TextField("0", text: $text).keyboardType(.decimalPad).focused($typing).accessibilityLabel(label)
            }
            .font(.title3.weight(.semibold)).padding(.horizontal, 14).frame(height: 48).inset(15)
            .contentShape(Rectangle()).onTapGesture { typing = true }
        }
        .toolbar {
            if typing { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { typing = false } } }
        }
        .onAppear { text = show }
        .onChange(of: value) { if !typing { text = show } }
        .onChange(of: text) { if typing { set(parsePrice(text)) } }
    }

    private var show: String { value.map { $0 == $0.rounded() ? String(Int($0)) : String(format: "%.2f", $0) } ?? "" }
}

// MARK: Below the answer

struct ShopCard: View {
    @Environment(Store.self) private var store
    var item: Item

    var body: some View {
        if let s = item.sums(store.rules) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What you keep, by app").font(.headline)
                Text("After fees and costs, if it sells for \(usd(s.range.typical)). Tap one to use it.").font(.subheadline).foregroundStyle(Color.soft).padding(.bottom, 4)
                ForEach(s.shops) { shop in
                    let on = shop == s.shop
                    Button { store.edit { $0.shop = shop } } label: { ShopRow(name: shop.name, keep: Sums.keep(shop, s.range.typical, store.rules), price: s.range.typical, on: on) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        }
    }
}

private struct ShopRow: View {
    var name: String, keep: Double, price: Double, on: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text(name).frame(width: 84, alignment: .leading)
            GeometryReader { g in
                Capsule().fill(on ? Color.accent : Color.primary.opacity(0.22))
                    .frame(width: g.size.width * share, height: 12)
                    .frame(maxHeight: .infinity)
            }
            Text(usd(keep)).fontWeight(.bold).monospacedDigit().frame(width: 58, alignment: .trailing)
        }
        .padding(.horizontal, 10).frame(height: 46)
        .background(Color.primary.opacity(on ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }

    private var share: CGFloat { CGFloat(min(1, max(0.03, keep / price))) }
}

struct ListingsCard: View {
    var item: Item
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("See real listings").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(item.links, id: \.0) { name, url in Link(name, destination: url).buttonStyle(SoftButton()) }
            }
            ForEach(item.sources, id: \.self) { s in Link(s.title, destination: s.url).font(.subheadline).underline().multilineTextAlignment(.leading).frame(minHeight: 36) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
    }
}

struct RecentCard: View {
    @Environment(Store.self) private var store
    @State private var sure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Recent checks").font(.headline)
                Spacer()
                if !store.items.isEmpty { Button("Clear") { sure = true }.font(.subheadline).frame(minHeight: 44) }
            }
            if store.items.isEmpty { Text("Items you check show up here.").font(.subheadline).foregroundStyle(Color.soft) }
            LazyVStack(spacing: 2) {
                ForEach(store.items) { i in
                    Button { store.currentID = i.id } label: { RecentRow(item: i, on: i.id == store.currentID, verdict: i.sums(store.rules)?.verdict) }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).glass()
        .confirmationDialog("Clear all recent checks?", isPresented: $sure, titleVisibility: .visible) { Button("Clear all", role: .destructive) { store.clear() } }
    }
}

private struct RecentRow: View {
    var item: Item, on: Bool, verdict: Verdict?

    var body: some View {
        HStack(spacing: 12) {
            Thumb(item: item, side: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium).lineLimit(1)
                Text(item.ask.map { "Asking \(usd($0))" } ?? "No price yet").font(.footnote).foregroundStyle(Color.soft)
            }
            Spacer(minLength: 6)
            if let verdict { Text(verdict.text).font(.subheadline.weight(.bold)).foregroundStyle(color(verdict)) }
        }
        .padding(8)
        .background(Color.primary.opacity(on ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }

    private var title: String {
        if !item.name.isEmpty { return item.name }
        if item.stage != .failed { return "Reading..." }
        return item.text.isEmpty ? "Not identified" : item.text
    }
}

// MARK: The bar at the bottom

struct Dock: View {
    @Environment(Store.self) private var store
    @State private var picked: [PhotosPickerItem] = []
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 8) {
            if !store.note.isEmpty {
                Text(store.note).font(.subheadline.weight(.semibold)).foregroundStyle(Color.pass).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
                    .task(id: store.note) { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { store.note = "" } }
            }
            if !typing {
                HStack(spacing: 8) {
                    Button { Task { await last() } } label: { Label("Check my last screenshot", systemImage: "viewfinder") }
                        .buttonStyle(SoftButton(strong: true))
                    PhotosPicker(selection: $picked, maxSelectionCount: 4, matching: .images) { Image(systemName: "photo.on.rectangle") }
                        .buttonStyle(SoftButton()).frame(width: 56).accessibilityLabel("Pick photos")
                    PasteButton(supportedContentTypes: [.image, .url, .plainText]) { paste($0) }
                        .labelStyle(.iconOnly).buttonBorderShape(.roundedRectangle(radius: 20)).controlSize(.large).tint(Color.accent)
                }
            }
            HStack(spacing: 8) {
                TextField("Or paste a link or type a title", text: $text).focused($typing).submitLabel(.go).onSubmit(go)
                    .padding(.horizontal, 14).frame(height: 46).inset(15)
                if !text.isEmpty { Button("Check", action: go).buttonStyle(SoftButton()).frame(width: 92) }
            }
        }
        .padding(10).glass(30).padding(.horizontal, 10).padding(.bottom, 4)
        .frame(maxWidth: 640)
        .animation(.snappy, value: typing)
        .foregroundStyle(Color.ink)
        .onChange(of: picked) { _, p in
            guard !p.isEmpty else { return }
            picked = []
            Task { send(await load(p)) }
        }
    }

    /// One tap from screenshot to answer. If he says no to photo access, the picker still works.
    private func last() async {
        switch await Photo.lastScreenshot() {
        case .found(let d): send([d])
        case .none: store.note = "No screenshots yet. Take one of a listing first."
        case .notAllowed: store.note = "Flipee can't see your photos. Allow it in iPhone Settings, or use the photo button."
        }
    }

    private func go() {
        typing = false
        store.start(images: [], text: text)
        if store.note.isEmpty { text = "" }
    }

    private func send(_ images: [Data]) {
        if images.isEmpty { store.note = "That image would not open. Try another." } else { store.start(images: images, text: "") }
    }

    private func paste(_ found: [NSItemProvider]) {
        if let p = found.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) {
            _ = p.loadDataRepresentation(for: .image) { d, _ in
                Task { @MainActor in
                    guard let d, let j = await Photo.shrink(d) else { send([]); return }
                    send([j])
                }
            }
        } else if let p = found.first(where: { $0.canLoadObject(ofClass: String.self) }) {
            _ = p.loadObject(ofClass: String.self) { s, _ in Task { @MainActor in store.start(images: [], text: s ?? "") } }
        } else if let p = found.first(where: { $0.canLoadObject(ofClass: URL.self) }) {
            _ = p.loadObject(ofClass: URL.self) { u, _ in Task { @MainActor in store.start(images: [], text: u?.absoluteString ?? "") } }
        }
    }
}
