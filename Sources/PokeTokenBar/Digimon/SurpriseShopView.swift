import SwiftUI

/// The shop tab (steps 19 and 22), laid out like the original PokeTokenBar shop: a points card on top,
/// the decorations as tiles with a picture of each (the scene's own pixel art and colors, `DecorArt`),
/// and the items (charm, fragment, golden Digimental) as cards with a picture, a line on what they do,
/// the price and a button. A decoration not owned is tried on in the scene above when clicked and bought
/// with the "Buy" line under its section; an owned one goes in use with one click. Items are bought from a
/// menu (two clicks), so a stray click never spends points.
@MainActor
struct SurpriseShopPanel: View {
    let digimon: DigimonStore
    let t: DigimonText
    /// Where a decoration is tried on before buying (the scene above the shop tab). nil: no try-on.
    var hub: DigimonSceneHub?
    /// The decoration whose "Buy" line is showing (and which is being tried on).
    @State var pending: DigimonDecor?

    private static let card = Color.secondary.opacity(0.06)

    var body: some View {
        let points = digimon.surprisePoints
        VStack(alignment: .leading, spacing: 12) {
            wallet(points)
            decorSection(.backdrop, title: t.backdropTitle, note: t.backdropNote, points: points)
            decorSection(.prop, title: t.propTitle, note: t.propNote, points: points)
            Text(t.itemsTitle).font(.callout.weight(.semibold))
            charmCard(points)
            itemCard(icon: "diamond.fill", tint: .orange, title: t.shopFragmentTitle, detail: t.fragmentDetail,
                     cost: DigimentalRules.exchangeCost) {
                menu(enabled: digimon.canExchangeSurprise, help: t.exchangeHelp(points)) {
                    ForEach(digimon.fragmentChoices, id: \.self) { d in
                        Button(t.digimental(d)) { digimon.exchangeSurprise(for: d) }
                    }
                }
            }
            itemCard(icon: "sparkles", tint: .digimentalGold, title: t.shopGoldenTitle, detail: t.goldenDetail,
                     cost: DigimentalRules.goldenTradeCost) {
                menu(enabled: digimon.canTradeForGolden, help: t.goldenTradeHelp(points)) {
                    ForEach(Digimental.golden, id: \.self) { d in
                        Button(t.digimental(d)) { digimon.tradeForGolden(d) }
                    }
                }
            }
        }
        .onDisappear { hub?.setPreview(nil) }
    }

    /// Shows the "Buy" line for a decoration and tries it on in the scene (nil: neither).
    private func pick(_ item: DigimonDecor?) {
        pending = item
        hub?.setPreview(item)
    }

    // MARK: Points

    private func wallet(_ points: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t.walletTitle).font(.caption).foregroundStyle(.secondary)
            Text(t.walletPoints(points)).font(.system(size: 24, weight: .bold)).monospacedDigit()
            Text(hub == nil ? t.shopHelp : t.shopHelpTryOn).font(.caption2).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Decorations

    private func decorSection(_ slot: DigimonDecor.Slot, title: String, note: String, points: Int) -> some View {
        let shop = digimon.shop
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.callout.weight(.semibold))
                Text(note).font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                // Back to no decoration in this slot (free).
                Button(t.decorReset(slot)) {
                    pick(nil)
                    digimon.useDecor(nil, in: slot)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(shop.inUse(slot) == nil ? Color.secondary.opacity(0.5) : Color.accentColor)
                .disabled(shop.inUse(slot) == nil)
                .help(t.decorResetHelp(slot))
            }
            if slot == .prop, let hub {
                // The desktop pet's prop can stay in storage while the popover scene keeps it (per Mac).
                Toggle(t.propOnDeskLabel, isOn: Binding(get: { !hub.deskHidesProp }, set: { hub.setDeskHidesProp(!$0) }))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .help(t.propOnDeskHelp)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(DigimonDecor.all(slot), id: \.self) { item in
                    decorTile(item, owned: shop.owned.contains(item), inUse: shop.inUse(slot) == item, points: points)
                }
            }
            if let item = pending, item.slot == slot { buyLine(item, points: points) }
        }
    }

    /// A picture of the decoration, its name and where it stands: in use, owned, being tried on, or its price.
    /// An owned one goes in use at once; one not owned is tried on and shows its "Buy" line.
    private func decorTile(_ item: DigimonDecor, owned: Bool, inUse: Bool, points: Int) -> some View {
        let affordable = owned || points >= item.price, trying = pending == item
        return Button {
            if owned {
                pick(nil)
                digimon.useDecor(item, in: item.slot)
            } else {
                pick(trying ? nil : item)
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                DecorThumbnail(item: item, lineColor: lineColor)
                    .frame(height: 58)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                HStack(spacing: 4) {
                    Text(t.decorName(item)).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 2)
                    if inUse {
                        Label(t.decorStatusInUse, systemImage: "checkmark").labelStyle(.titleAndIcon)
                            .font(.caption2.weight(.semibold)).foregroundStyle(Color.accentColor)
                    } else if trying {
                        Text(t.decorStatusTrying).font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    } else if owned {
                        Text(t.decorStatusOwned).font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text(t.price(item.price)).font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(affordable ? Color.primary : Color.secondary)
                    }
                }
                .lineLimit(1)
            }
            .padding(7)
            .background(Self.card)
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(inUse ? Color.accentColor : trying ? Color.orange : Color.clear, lineWidth: 1.5))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .opacity(affordable ? 1 : 0.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!affordable)
        .help("\(t.decorBlurb(item)) · \(t.decorHelp(item, owned: owned, inUse: inUse, points: points))")
        .accessibilityLabel(t.decorName(item))
        .accessibilityValue(t.decorHelp(item, owned: owned, inUse: inUse, points: points))
    }

    /// "해변 배경을 25점에 살까요?  [사기] [취소]": the second click of a purchase.
    private func buyLine(_ item: DigimonDecor, points: Int) -> some View {
        HStack(spacing: 8) {
            Text(t.decorConfirm(item)).font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(t.decorBuyButton) {
                digimon.buyDecor(item)
                pick(nil)
            }
            .controlSize(.small)
            .keyboardShortcut(.defaultAction)
            .disabled(points < item.price)
            Button(t.decorCancel) { pick(nil) }
                .controlSize(.small)
        }
        .padding(.top, 2)
    }

    /// The line's egg color, for the flag.
    private var lineColor: String? { digimon.engine.catalog.lines[digimon.state.partner.lineID]?.eggColorHex }

    // MARK: Items

    private func charmCard(_ points: Int) -> some View {
        itemCard(icon: "seal.fill", tint: .purple, title: t.charmTitle, detail: t.charmDetail, cost: ShopRules.charmCost) {
            if let charm = digimon.charm {
                Label(t.charmHeld(charm), systemImage: "checkmark.seal.fill").font(.caption.weight(.semibold))
                    .foregroundStyle(DigimonStatusView.color(charm))
                    .help(t.charmWaiting(charm))
            } else {
                menu(enabled: digimon.canBuyCharm, help: digimon.canBuyCharm ? t.charmHelp : t.charmNeeds(points)) {
                    ForEach(ShopRules.charmAttributes, id: \.self) { a in
                        Button(t.charmBuy(a)) { digimon.buyCharm(a) }
                    }
                }
            }
        }
        .help(t.charmHelp)
    }

    /// Like the original shop's item card: a picture, the name, what it does, then the price and a button.
    private func itemCard<Action: View>(icon: String, tint: Color, title: String, detail: String, cost: Int,
                                        @ViewBuilder action: () -> Action) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon).font(.system(size: 22)).foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Text(t.priceLabel(cost)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 4)
                action()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.card)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func menu<Items: View>(enabled: Bool, help: String, @ViewBuilder items: () -> Items) -> some View {
        Menu { items() } label: { Text(t.shopPick) }
            .menuStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .disabled(!enabled)
            .help(help)
    }
}

// MARK: Pictures

/// The decorations' pixel art and colors, the same as the scene's (`PLANT`, `LANTERN`, `TENT`, the backdrops'
/// CSS in DigimonSceneHTML). DigimonSceneDecorTests keeps the two equal.
enum DecorArt {
    static let plant = ["..l...l..", ".lLl.lLl.", ".lLLlLLl.", "..lLLLl..", "...lLl...", "....s....", "....s....",
                        ".ppppppp.", ".pPPPPPp.", "..pPPPp..", "..pPPPp..", "...ppp..."]
    static let plantColors: [Character: String] = ["l": "#3f8f3a", "L": "#6cc45a", "s": "#4f7a32", "p": "#8a4a2a", "P": "#c56b3c"]
    static let lantern = [".kkk.", "kgGgk", "kGwGk", "kgGgk", ".kkk."]
    static let lanternLit: [Character: String] = ["k": "#3b3f4a", "g": "#e0a52a", "G": "#ffd76a", "w": "#fff6d0"]
    static let lanternOff: [Character: String] = ["k": "#3b3f4a", "g": "#a89a78", "G": "#cfc39e", "w": "#e8dfc4"]
    /// A triangle with an outline and a dark door (the scene works it out the same way).
    static let tent: [String] = {
        let h = 11, w = h * 2 - 1, mid = h - 1
        return (0..<h).map { r in
            String((0..<w).map { k -> Character in
                let d = abs(k - mid)
                if d > r { return "." }
                if d == r || r == h - 1 { return "t" }
                if r >= 4 && Double(d) <= Double(r - 4) * 0.7 { return "d" }
                return k < mid ? "T" : "U"
            })
        }
    }()
    static let tentColors: [Character: String] = ["t": "#8a3a26", "T": "#e8743e", "U": "#cf5f30", "d": "#3a2018"]

    /// Sky top, sky bottom and ground, as the popover scene's CSS has them.
    static func sky(_ item: DigimonDecor?, dark: Bool) -> [String] {
        switch (item, dark) {
        case (.sunset?, false): return ["#ff9f6e", "#ffd9a8", "#d9b48a"]
        case (.sunset?, true): return ["#2e2346", "#7a4360", "#3a2c35"]
        case (.beach?, false): return ["#8fd0ff", "#e4f5ff", "#efdcab"]
        case (.beach?, true): return ["#101c36", "#1f3a5a", "#3b3527"]
        case (.night?, _): return ["#0b1230", "#1f2b57", "#262b3d"]
        case (.digital?, _): return ["#03130b", "#0a2a1a", "#0d2317"]
        case (_, false): return ["#e8f0fb", "#f8f4ea", "#ebe3cf"]
        case (_, true): return ["#1f2735", "#26272c", "#2f3035"]
        }
    }
}

extension Color {
    /// "#rrggbb" or "rrggbb".
    init(hexString: String) {
        let hex = UInt32(hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// A small picture of a decoration: a backdrop's sky with its sun, moon, sea or grid, or a prop standing on
/// the plain scene's ground.
@MainActor
struct DecorThumbnail: View {
    let item: DigimonDecor
    var lineColor: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            let dark = scheme == .dark
            let backdrop = item.slot == .backdrop ? item : nil
            let sky = DecorArt.sky(backdrop, dark: dark).map(Color.init(hexString:))
            let w = size.width, h = size.height, hz = (h * 0.8).rounded()
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: hz)),
                     with: .linearGradient(Gradient(colors: [sky[0], sky[1]]), startPoint: .zero, endPoint: CGPoint(x: 0, y: hz)))
            ctx.fill(Path(CGRect(x: 0, y: hz, width: w, height: h - hz)), with: .color(sky[2]))
            if item.slot == .backdrop { drawSky(&ctx, w: w, h: h, hz: hz, dark: dark) } else { drawProp(&ctx, w: w, hz: hz, dark: dark) }
        }
        .accessibilityHidden(true)
    }

    private func rect(_ ctx: inout GraphicsContext, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: String) {
        ctx.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(Color(hexString: c)))
    }

    private func disc(_ ctx: inout GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ c: String) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Color(hexString: c)))
    }

    private func drawSky(_ ctx: inout GraphicsContext, w: Double, h: Double, hz: Double, dark: Bool) {
        switch item {
        case .sunset:
            // The sun half under the horizon, and a cloud.
            var sun = ctx
            sun.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: hz)))
            disc(&sun, w * 0.3, hz + (dark ? 4 : 1), h * 0.26, dark ? "#ff7a5a" : "#ffd36b")
            disc(&sun, w * 0.3, hz + (dark ? 4 : 1), h * 0.16, dark ? "#ffb08a" : "#fff0b0")
            ctx.fill(Path(roundedRect: CGRect(x: w * 0.62, y: h * 0.18, width: w * 0.2, height: h * 0.09), cornerRadius: 3),
                     with: .color(Color.white.opacity(dark ? 0.3 : 0.8)))
        case .night:
            // A crescent moon and stars.
            for (x, y) in [(0.1, 0.2), (0.25, 0.45), (0.42, 0.15), (0.55, 0.38), (0.68, 0.6), (0.3, 0.68), (0.92, 0.5)] {
                rect(&ctx, w * x, h * y, 2, 2, "#fffbe0")
            }
            // The crescent: the moon with a second disc cut out of it (not painted over, so no edge shows).
            var moon = ctx
            let r = h * 0.13
            moon.clip(to: Path(ellipseIn: CGRect(x: w * 0.8 - h * 0.07 - r, y: h * 0.31 - r, width: r * 2, height: r * 2)), options: .inverse)
            disc(&moon, w * 0.8, h * 0.28, h * 0.14, "#f4efc8")
        case .beach:
            // The sea over the sand with waves, and a sun (a moon at night).
            rect(&ctx, 0, hz - h * 0.13, w, h * 0.13, dark ? "#1d4a72" : "#4aa8e0")
            for x in stride(from: 4.0, to: w, by: 14) { rect(&ctx, x, hz - 2, 5, 1.5, dark ? "#9fb8d6" : "#ffffff") }
            disc(&ctx, w * 0.84, h * 0.25, h * 0.1, dark ? "#f4efc8" : "#fff3a8")
        case .digital:
            // A grid in the sky and the floor's lines running toward the middle of the horizon.
            let line = Color(red: 0.24, green: 1, blue: 0.55)
            for x in stride(from: 6.0, to: w, by: 14) { ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: hz)), with: .color(line.opacity(0.14))) }
            for y in stride(from: 6.0, to: hz, by: 12) { ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: 1)), with: .color(line.opacity(0.14))) }
            for k in -6...6 {
                var p = Path()
                p.move(to: CGPoint(x: w / 2 + Double(k) * 5, y: hz))
                p.addLine(to: CGPoint(x: w / 2 + Double(k) * 22, y: h))
                ctx.stroke(p, with: .color(line.opacity(0.35)), lineWidth: 0.8)
            }
            ctx.fill(Path(CGRect(x: 0, y: hz, width: w, height: 1)), with: .color(line.opacity(0.5)))
        default: break
        }
    }

    private func drawProp(_ ctx: inout GraphicsContext, w: Double, hz: Double, dark: Bool) {
        func pixels(_ rows: [String], _ colors: [Character: String], P: Double, x0: Double, y0: Double) {
            for (r, row) in rows.enumerated() {
                for (k, v) in row.enumerated() where v != "." {
                    if let c = colors[v] { rect(&ctx, x0 + Double(k) * P, y0 + Double(r) * P, P, P, c) }
                }
            }
        }
        let room = hz - 4
        switch item {
        case .plant:
            let P = min(3, (room / 12).rounded(.down)), x0 = (w - 9 * P) / 2
            pixels(DecorArt.plant, DecorArt.plantColors, P: P, x0: x0, y0: hz - 12 * P)
        case .tent:
            let P = min(3, (room / 11).rounded(.down)), x0 = (w - 21 * P) / 2
            pixels(DecorArt.tent, DecorArt.tentColors, P: P, x0: x0, y0: hz - 11 * P)
        case .lantern:
            // A post with an arm and the lantern hanging from it, lit in the dark.
            let P = min(3, (room / 15).rounded(.down)), x0 = (w - 5 * P) / 2
            if dark {
                ctx.fill(Path(ellipseIn: CGRect(x: x0 + 3.5 * P - 7 * P, y: hz - 10.5 * P - 7 * P, width: 14 * P, height: 14 * P)),
                         with: .radialGradient(Gradient(colors: [Color(hexString: "#ffd66e").opacity(0.45), .clear]),
                                               center: CGPoint(x: x0 + 3.5 * P, y: hz - 10.5 * P), startRadius: 0, endRadius: 7 * P))
            }
            rect(&ctx, x0, hz - 15 * P, P, 15 * P, "#4a4036")
            rect(&ctx, x0, hz - 15 * P, 4 * P, P, "#4a4036")
            rect(&ctx, x0 + 3 * P, hz - 14 * P, P, P, "#4a4036")
            pixels(DecorArt.lantern, dark ? DecorArt.lanternLit : DecorArt.lanternOff, P: P, x0: x0 + P, y0: hz - 13 * P)
        case .flag:
            // The line's egg color on a pole.
            let P = min(3, (room / 18).rounded(.down)), x0 = (w - 9 * P) / 2
            let hex = lineColor.map { $0.hasPrefix("#") ? $0 : "#" + $0 } ?? "#e0533a"
            rect(&ctx, x0 - P, hz - P, 4 * P, P, "#8a8f99")
            rect(&ctx, x0, hz - 17 * P, P, 16 * P, "#5b4a3a")
            rect(&ctx, x0, hz - 18 * P, P, P, "#ffd84a")
            rect(&ctx, x0 + P, hz - 17 * P, 8 * P, 5 * P, hex)
            ctx.fill(Path(CGRect(x: x0 + P, y: hz - 17 * P, width: 8 * P, height: P)), with: .color(.black.opacity(0.22)))
            ctx.fill(Path(CGRect(x: x0 + P, y: hz - 13 * P, width: 8 * P, height: P)), with: .color(.black.opacity(0.22)))
        default: break
        }
    }
}
