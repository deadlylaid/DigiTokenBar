import SwiftUI

/// The surprise shop (step 19), opened from "놀람 n" on the home's stamp row: the evolution charm,
/// the fragment and golden Digimental trades (also in the dex) and the decorations. Buying always
/// takes two clicks (a menu, or a decoration and then "Buy" on the line under it), so a stray click
/// never spends points; owned decorations switch with one click.
@MainActor
struct SurpriseShopPanel: View {
    let digimon: DigimonStore
    let t: DigimonText
    /// The decoration whose "Buy" line is showing.
    @State var pending: DigimonDecor?

    var body: some View {
        let points = digimon.surprisePoints
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.bubble.fill").font(.caption).foregroundStyle(.orange)
                Text(t.shopTitle).font(.caption.weight(.semibold))
                Spacer(minLength: 0)
                Text(t.shopPoints(points)).font(.caption.weight(.semibold)).monospacedDigit()
            }
            Text(t.shopHelp).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            charmRow(points)
            tradeRow(t.shopFragmentTitle, cost: DigimentalRules.exchangeCost) {
                menu(t.shopPick, systemImage: "diamond", enabled: digimon.canExchangeSurprise,
                     help: t.exchangeHelp(points)) {
                    ForEach(digimon.fragmentChoices, id: \.self) { d in
                        Button(t.digimental(d)) { digimon.exchangeSurprise(for: d) }
                    }
                }
            }
            tradeRow(t.shopGoldenTitle, cost: DigimentalRules.goldenTradeCost) {
                menu(t.shopPick, systemImage: "sparkles", enabled: digimon.canTradeForGolden,
                     help: t.goldenTradeHelp(points)) {
                    ForEach(Digimental.golden, id: \.self) { d in
                        Button(t.digimental(d)) { digimon.tradeForGolden(d) }
                    }
                }
                .tint(Color.digimentalGold)
            }
            Divider()
            decorSection(.backdrop, title: t.backdropTitle, note: t.backdropNote, points: points)
            decorSection(.prop, title: t.propTitle, note: t.propNote, points: points)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.2)))
    }

    private func charmRow(_ points: Int) -> some View {
        tradeRow(t.charmTitle, cost: ShopRules.charmCost) {
            if let charm = digimon.charm {
                Label(t.charmHeld(charm), systemImage: "seal.fill").font(.caption.weight(.semibold))
                    .foregroundStyle(DigimonStatusView.color(charm))
                    .help(t.charmWaiting(charm))
            } else {
                menu(t.charmMenu, systemImage: "seal", enabled: digimon.canBuyCharm,
                     help: digimon.canBuyCharm ? t.charmHelp : t.charmNeeds(points)) {
                    ForEach(ShopRules.charmAttributes, id: \.self) { a in
                        Button(t.charmBuy(a)) { digimon.buyCharm(a) }
                    }
                }
            }
        }
        .help(t.charmHelp)
    }

    /// "진화 부적 · 10점   [부적 고르기]".
    private func tradeRow<Action: View>(_ title: String, cost: Int, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.caption).lineLimit(1)
            Text(t.price(cost)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            Spacer(minLength: 4)
            action()
        }
    }

    private func menu<Items: View>(_ title: String, systemImage: String, enabled: Bool, help: String,
                                   @ViewBuilder items: () -> Items) -> some View {
        Menu { items() } label: { Label(title, systemImage: systemImage).font(.caption) }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .controlSize(.small)   // the menu button ignores the label's font
            .fixedSize()
            .disabled(!enabled)
            .help(help)
    }

    private func decorSection(_ slot: DigimonDecor.Slot, title: String, note: String, points: Int) -> some View {
        let shop = digimon.shop
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title).font(.caption.weight(.semibold))
                Text(note).font(.caption2).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 4)], alignment: .leading, spacing: 4) {
                noneChip(slot, inUse: shop.inUse(slot) == nil)
                ForEach(DigimonDecor.all(slot), id: \.self) { item in
                    decorChip(item, owned: shop.owned.contains(item), inUse: shop.inUse(slot) == item, points: points)
                }
            }
            if let item = pending, item.slot == slot { buyLine(item, points: points) }
        }
    }

    /// "노을 배경을 15점에 살까요?  [사기] [취소]": the second click of a purchase.
    private func buyLine(_ item: DigimonDecor, points: Int) -> some View {
        HStack(spacing: 8) {
            Text(t.decorConfirm(item)).font(.caption2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(t.decorBuyButton) {
                digimon.buyDecor(item)
                pending = nil
            }
            .controlSize(.small)
            .keyboardShortcut(.defaultAction)
            .disabled(points < item.price)
            Button(t.decorCancel) { pending = nil }
                .controlSize(.small)
        }
        .padding(.top, 2)
    }

    private func noneChip(_ slot: DigimonDecor.Slot, inUse: Bool) -> some View {
        Button {
            pending = nil
            digimon.useDecor(nil, in: slot)
        } label: {
            chipLabel(Text(t.decorNone(slot)), icon: nil, swatch: nil, trailing: nil, inUse: inUse, dim: false)
        }
        .buttonStyle(.plain)
        .help(inUse ? t.decorInUse : t.decorClickToUse)
    }

    /// An owned one goes in use at once; one not owned shows its "Buy" line (a second click buys).
    private func decorChip(_ item: DigimonDecor, owned: Bool, inUse: Bool, points: Int) -> some View {
        let affordable = owned || points >= item.price
        let help = t.decorHelp(item, owned: owned, inUse: inUse, points: points)
        return Button {
            if owned {
                pending = nil
                digimon.useDecor(item, in: item.slot)
            } else {
                pending = pending == item ? nil : item
            }
        } label: {
            chipLabel(Text(t.decorName(item)), icon: Self.icon(item), swatch: Self.swatch(item),
                      trailing: owned ? nil : t.price(item.price), inUse: inUse, picked: pending == item,
                      dim: !affordable)
        }
        .buttonStyle(.plain)
        .disabled(!affordable)
        .help(help)
        .accessibilityLabel(t.decorName(item))
        .accessibilityValue(help)
    }

    private func chipLabel(_ name: Text, icon: String?, swatch: [Color]?, trailing: String?, inUse: Bool,
                           picked: Bool = false, dim: Bool) -> some View {
        HStack(spacing: 4) {
            if let swatch {
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: swatch, startPoint: .top, endPoint: .bottom))
                    .frame(width: 10, height: 10)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.secondary.opacity(0.3)))
            }
            if let icon { Image(systemName: icon).font(.caption2) }
            name.font(.caption2.weight(inUse ? .bold : .regular)).lineLimit(1)
            Spacer(minLength: 0)
            if inUse { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) }
            if let trailing { Text(trailing).font(.caption2).foregroundStyle(.secondary).monospacedDigit() }
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .windowBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .strokeBorder(inUse ? Color.accentColor : picked ? Color.orange : Color.secondary.opacity(0.25),
                          lineWidth: inUse || picked ? 1.5 : 1))
        .opacity(dim ? 0.5 : 1)
        .contentShape(Rectangle())
    }

    /// The backdrop's sky colors, the same as the scene's (light appearance).
    static func swatch(_ item: DigimonDecor) -> [Color]? {
        func c(_ hex: UInt32) -> Color {
            Color(red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
        }
        switch item {
        case .sunset: return [c(0xff9f6e), c(0xffd9a8)]
        case .night: return [c(0x0b1230), c(0x1f2b57)]
        case .beach: return [c(0x8fd0ff), c(0x4aa8e0), c(0xefdcab)]
        case .digital: return [c(0x03130b), c(0x1c7a46)]
        case .plant, .flag, .lantern, .tent: return nil
        }
    }

    static func icon(_ item: DigimonDecor) -> String? {
        switch item {
        case .plant: return "leaf.fill"
        case .flag: return "flag.fill"
        case .lantern: return "lightbulb.fill"
        case .tent: return "tent.fill"
        case .sunset, .night, .beach, .digital: return nil
        }
    }
}
