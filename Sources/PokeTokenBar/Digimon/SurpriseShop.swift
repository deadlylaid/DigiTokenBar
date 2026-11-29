import Foundation

// The surprise shop (step 19, docs/digimon/step19-surprise-shop.md, user decisions 2026-11-29):
// surprise points (from visitors) buy an evolution charm or decorations, next to the fragment and
// golden Digimental trades that were already there. Nothing here is drawn: every purchase gives
// exactly what the user picked, so the "no rerolls, nothing bought by chance" rule of step 12 holds.
//
// - Evolution charm (10 points): the next chance evolution (step 14) adds `charmBonus` to the
//   weight of candidates of the attribute the user picked. The card still decides which routes are
//   open. It is used up only by a draw where it makes a difference (candidates of its attribute
//   and of another one); any other evolution leaves it for the next.
// - Decorations: backdrops for the popover scene (the desktop pet has no background of its own)
//   and props that stand on the ground in both scenes. Bought once, kept, one of each slot in use.

/// A decoration the surprise shop sells.
enum DigimonDecor: String, CaseIterable, Sendable {
    // Backdrops (the popover and home window scene).
    case sunset, night, beach, digital
    // Props (on the ground of every scene, the desktop pet's too).
    case plant, flag, lantern, tent

    enum Slot: Sendable { case backdrop, prop }

    var slot: Slot {
        switch self {
        case .sunset, .night, .beach, .digital: return .backdrop
        case .plant, .flag, .lantern, .tent: return .prop
        }
    }

    /// Surprise points (user decision: 15 to 40).
    var price: Int {
        switch self {
        case .sunset: return 15
        case .night: return 20
        case .beach: return 25
        case .digital: return 40
        case .plant: return 15
        case .flag: return 15
        case .lantern: return 20
        case .tent: return 30
        }
    }

    static func all(_ slot: Slot) -> [DigimonDecor] { allCases.filter { $0.slot == slot } }
}

enum ShopRules {
    static let charmCost = 10
    /// Added to the draw weight of the charm's attribute (as much as keeping the current attribute).
    static let charmBonus = 0.5
    /// The attributes a charm can be for (Unknown is not one the user steers).
    static let charmAttributes: [DigimonAttribute] = [.vaccine, .data, .virus, .free]
}

/// What the surprise shop sold: the charm waiting for the next chance evolution and the
/// decorations. Decoded leniently: a value another version wrote that this one does not know is
/// dropped instead of failing the whole save.
struct ShopBook: Codable, Sendable, Equatable {
    var charm: DigimonAttribute?
    var owned: Set<DigimonDecor> = []
    var backdrop: DigimonDecor?
    var prop: DigimonDecor?

    init(charm: DigimonAttribute? = nil, owned: Set<DigimonDecor> = [], backdrop: DigimonDecor? = nil,
         prop: DigimonDecor? = nil) {
        self.charm = charm
        self.owned = owned
        self.backdrop = backdrop
        self.prop = prop
    }

    func inUse(_ slot: DigimonDecor.Slot) -> DigimonDecor? { slot == .backdrop ? backdrop : prop }

    private enum CodingKeys: String, CodingKey { case charm, owned, backdrop, prop }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let charm = (try? c.decodeIfPresent(String.self, forKey: .charm)).flatMap { $0 }.flatMap(DigimonAttribute.init)
        self.charm = charm.flatMap { ShopRules.charmAttributes.contains($0) ? $0 : nil }
        let owned = (try? c.decodeIfPresent([String].self, forKey: .owned)).flatMap { $0 } ?? []
        self.owned = Set(owned.compactMap(DigimonDecor.init))
        func decor(_ key: CodingKeys, _ slot: DigimonDecor.Slot) -> DigimonDecor? {
            let item = (try? c.decodeIfPresent(String.self, forKey: key)).flatMap { $0 }.flatMap(DigimonDecor.init)
            return item?.slot == slot ? item : nil
        }
        backdrop = decor(.backdrop, .backdrop)
        prop = decor(.prop, .prop)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(charm?.rawValue, forKey: .charm)
        try c.encode(DigimonDecor.allCases.filter(owned.contains).map(\.rawValue), forKey: .owned)
        try c.encodeIfPresent(backdrop?.rawValue, forKey: .backdrop)
        try c.encodeIfPresent(prop?.rawValue, forKey: .prop)
    }

    /// A decoration in use must be owned (an edited or imported file could say otherwise).
    func sanitized() -> ShopBook {
        var book = self
        if let item = backdrop, !owned.contains(item) { book.backdrop = nil }
        if let item = prop, !owned.contains(item) { book.prop = nil }
        return book
    }
}

extension EvolutionEngine {
    /// Spends `charmCost` surprise points on a charm for `attribute`. False with fewer points, while
    /// a charm is still waiting (one at a time), or for an attribute a charm cannot be for.
    @discardableResult
    func buyCharm(_ state: inout DigimonState, _ attribute: DigimonAttribute) -> Bool {
        guard ShopRules.charmAttributes.contains(attribute), state.shop?.charm == nil,
              var luck = state.luck, luck.surprise >= ShopRules.charmCost else { return false }
        luck.surprise -= ShopRules.charmCost
        state.luck = luck
        var book = state.shop ?? ShopBook()
        book.charm = attribute
        state.shop = book
        return true
    }

    /// The draw is a real one (step 14): more than one open route, no earned hidden evolution, and a
    /// timed stage. Anything else takes the best route without drawing.
    func isDrawn(_ options: [String], for state: DigimonState) -> Bool {
        options.count > 1 && !options.contains { rules.hidden[$0] != nil }
            && state.partner.stageStartedAt != nil && state.partner.speciesKey != nil
    }

    /// The charm makes a difference to this draw: it is a real draw with candidates of the charm's
    /// attribute and of another one. Only then is it used up.
    func charmApplies(_ charm: DigimonAttribute, to options: [String], for state: DigimonState) -> Bool {
        guard isDrawn(options, for: state) else { return false }
        let attributes = options.compactMap { catalog.species($0)?.attribute }
        return attributes.contains(charm) && attributes.contains { $0 != charm }
    }

    /// Spends the decoration's price on it and puts it in use. False with fewer points or when it is
    /// owned already (owned ones are put in use with `useDecor`, for free).
    @discardableResult
    func buyDecor(_ state: inout DigimonState, _ item: DigimonDecor) -> Bool {
        var book = state.shop ?? ShopBook()
        guard !book.owned.contains(item), var luck = state.luck, luck.surprise >= item.price else { return false }
        luck.surprise -= item.price
        state.luck = luck
        book.owned.insert(item)
        state.shop = book
        return useDecor(&state, item, in: item.slot)
    }

    /// Puts an owned decoration in use in its slot, or clears the slot with nil. False for one not owned.
    @discardableResult
    func useDecor(_ state: inout DigimonState, _ item: DigimonDecor?, in slot: DigimonDecor.Slot) -> Bool {
        var book = state.shop ?? ShopBook()
        if let item {
            guard item.slot == slot, book.owned.contains(item) else { return false }
        }
        if slot == .backdrop { book.backdrop = item } else { book.prop = item }
        state.shop = book
        return true
    }
}

// MARK: Text

extension DigimonText {
    // Hand care (step 25).
    var feedMenu: String { ko ? "먹이 주기" : "Feed" }
    var tossMenu: String { ko ? "공 던져 주기" : "Throw a ball" }
    var feedButtonHelp: String { ko ? "먹이 주기 (재미로만, 경험치는 없어요)" : "Feed it (just for fun, no experience)" }
    var tossButtonHelp: String { ko ? "공 던져 주기 (재미로만, 경험치는 없어요)" : "Throw it a ball (just for fun, no experience)" }
    var treatYum: String { ko ? "냠냠!" : "Yum!" }
    var treatFull: String { ko ? "배불러…" : "I'm full…" }
    var tossAgain: String { ko ? "또 던져 줘!" : "Again!" }
    var tossTired: String { ko ? "헥헥… 좀 쉴래" : "Phew… a break" }

    var shopTitle: String { ko ? "상점" : "Shop" }
    var shopTab: String { ko ? "상점" : "Shop" }
    var walletTitle: String { ko ? "놀람 점수" : "Surprise points" }
    func walletPoints(_ points: Int) -> String { ko ? "\(points)점" : "\(points)" }
    var itemsTitle: String { ko ? "아이템" : "Items" }
    func priceLabel(_ points: Int) -> String { ko ? "가격 \(points)점" : "Price \(points) pts" }
    var charmDetail: String {
        ko ? "다음 진화 한 번, 고른 속성 쪽으로 운이 더 기울어요. 카드가 열지 않은 길은 그래도 못 가요."
           : "For the next evolution, luck leans further toward the attribute you pick. Closed routes stay closed."
    }
    var fragmentDetail: String {
        ko ? "원하는 디지멘탈 조각 하나. 같은 조각 3개가 모이면 디지멘탈이 돼요."
           : "A Digimental fragment of your choice. Three of a kind make a Digimental."
    }
    var goldenDetail: String {
        ko ? "기적이나 운명의 디지멘탈 하나. 성장기에서 바로 높은 아머체로 진화할 수 있어요."
           : "The Digimental of Miracles or of Fate. A Child can armor-evolve straight into a high form."
    }
    func decorReset(_ slot: DigimonDecor.Slot) -> String { ko ? "넣어 두기" : "Put away" }
    func decorResetHelp(_ slot: DigimonDecor.Slot) -> String {
        slot == .backdrop ? (ko ? "배경을 넣어 두고 기본 하늘로 돌아가요. 산 배경은 보관돼요. 타일을 누르면 다시 꺼내요."
                                : "Puts the backdrop away for the plain sky. It stays yours: click its tile to take it out again.")
                          : (ko ? "소품을 넣어 둬요. 산 소품은 보관돼요. 타일을 누르면 다시 꺼내요."
                                : "Puts the prop away. It stays yours: click its tile to take it out again.")
    }
    var propOnDeskLabel: String { ko ? "바탕화면에도 놓기" : "Also on the desktop" }
    var propOnDeskHelp: String {
        ko ? "끄면 바탕화면 펫 옆의 소품만 넣어 둬요. 팝오버 장면에는 그대로 있어요. 이 Mac에만 적용돼요."
           : "Off: the desktop pet's prop is put away, the popover scene keeps it. This Mac only."
    }
    var decorStatusInUse: String { ko ? "쓰는 중" : "In use" }
    var decorStatusOwned: String { ko ? "보관 중" : "Stored" }
    var decorStatusTrying: String { ko ? "입어 보는 중" : "Trying on" }
    /// One line on what the decoration looks like.
    func decorBlurb(_ item: DigimonDecor) -> String {
        switch item {
        case .sunset: return ko ? "해가 지는 하늘과 흐르는 구름" : "A setting sun and drifting clouds"
        case .night: return ko ? "별이 반짝이는 밤과 초승달" : "A twinkling night sky with a crescent moon"
        case .beach: return ko ? "물결이 밀려오는 바다와 모래" : "Waves rolling onto the sand"
        case .digital: return ko ? "격자와 데이터가 흐르는 디지털 월드" : "The Digital World's grid and rising data"
        case .plant: return ko ? "작은 화분" : "A small potted plant"
        case .flag: return ko ? "키우는 줄기의 알 색으로 나부끼는 깃발" : "A flag in your line's egg color"
        case .lantern: return ko ? "어두워지면 켜지는 등불" : "A lantern that lights up in the dark"
        case .tent: return ko ? "작은 캠핑 텐트" : "A little camping tent"
        }
    }
    /// The tab with a dot: something new can be bought since the shop was last open.
    var shopTabNews: String { ko ? "상점 •" : "Shop •" }
    var shopHelpTryOn: String {
        ko ? "손님이 오면 놀람 점수가 쌓여요. 꾸미기를 누르면 위 장면에 먼저 입혀 보고, '사기'를 눌러야 사요. 뽑기는 없어요."
           : "Visitors bring surprise points. Click a decoration to try it on in the scene above; it is bought only with 'Buy'. No draws."
    }
    func shopPoints(_ points: Int) -> String { ko ? "놀람 \(points)점" : "\(points) surprise points" }
    var shopHelp: String {
        ko ? "손님이 오면 놀람 점수가 쌓여요. 점수로 고른 것을 그대로 받아요(뽑기 없음)."
           : "Visitors bring surprise points. Points buy exactly what you pick (no draws)."
    }
    var shopOpenHelp: String { ko ? "상점에서 놀람 점수 쓰기" : "Spend surprise points in the shop" }
    func price(_ points: Int) -> String { ko ? "\(points)점" : "\(points) pts" }

    // Charm
    var charmTitle: String { ko ? "진화 부적" : "Evolution charm" }
    func charmBuy(_ attribute: DigimonAttribute) -> String {
        let name = self.attribute(attribute) ?? "?"
        return ko ? "\(name) 부적 (\(ShopRules.charmCost)점)" : "\(name) charm (\(ShopRules.charmCost) pts)"
    }
    var charmMenu: String { ko ? "부적 고르기" : "Pick a charm" }
    func charmHeld(_ attribute: DigimonAttribute) -> String {
        let name = self.attribute(attribute) ?? "?"
        return ko ? "\(name) 부적" : "\(name) charm"
    }
    var charmHelp: String {
        ko ? "다음 진화 한 번, 고른 속성 쪽으로 운이 더 기울어요. 카드 조건이 열지 않은 길은 그래도 못 가요. 그 속성 후보와 다른 속성 후보가 함께 있는 진화에서만 쓰이고, 아니면 다음 진화까지 남아요. 한 번에 하나만 가질 수 있어요."
           : "For the next evolution, luck leans further toward the attribute you pick. Routes the card keeps closed stay closed. It is used only when that evolution has candidates of its attribute and of another; otherwise it waits for the next. One at a time."
    }
    func charmWaiting(_ attribute: DigimonAttribute) -> String {
        let name = self.attribute(attribute) ?? "?"
        return ko ? "\(name) 부적이 다음 진화를 기다려요" : "A \(name) charm waits for the next evolution"
    }
    func charmNeeds(_ points: Int) -> String {
        ko ? "\(ShopRules.charmCost)점이 필요해요 (지금 \(points)점)" : "Needs \(ShopRules.charmCost) points (you have \(points))"
    }

    // Digimentals (the trades step 13 and 16 already had, gathered here too)
    var shopFragmentTitle: String { ko ? "디지멘탈 조각" : "Digimental fragment" }
    var shopGoldenTitle: String { ko ? "황금 디지멘탈" : "Golden Digimental" }

    // Decorations
    var backdropTitle: String { ko ? "배경" : "Backdrop" }
    var backdropNote: String { ko ? "팝오버·홈 창 장면" : "Popover and home window scene" }
    var propTitle: String { ko ? "소품" : "Prop" }
    var propNote: String { ko ? "바탕화면 펫과 팝오버 장면" : "Desktop pet and popover scene" }
    func decorNone(_ slot: DigimonDecor.Slot) -> String {
        slot == .backdrop ? (ko ? "기본" : "Default") : (ko ? "없음" : "None")
    }
    func decorName(_ item: DigimonDecor) -> String {
        switch item {
        case .sunset: return ko ? "노을" : "Sunset"
        case .night: return ko ? "밤하늘" : "Night sky"
        case .beach: return ko ? "해변" : "Beach"
        case .digital: return ko ? "디지털 월드" : "Digital World"
        case .plant: return ko ? "화분" : "Potted plant"
        case .flag: return ko ? "깃발" : "Flag"
        case .lantern: return ko ? "등불" : "Lantern"
        case .tent: return ko ? "텐트" : "Tent"
        }
    }
    /// "노을 배경을 15점에 살까요?" (the line under the chips before buying).
    func decorConfirm(_ item: DigimonDecor) -> String {
        let kind = item.slot == .backdrop ? (ko ? "배경" : "backdrop") : (ko ? "소품" : "prop")
        return ko ? "\(decorName(item)) \(kind)을 \(item.price)점에 살까요?"
                  : "Buy the \(decorName(item)) \(kind) for \(item.price) points?"
    }
    var decorBuyButton: String { ko ? "사기" : "Buy" }
    var decorCancel: String { ko ? "취소" : "Cancel" }
    /// The menus' label in the shop (the row already names the thing and its price).
    var shopPick: String { ko ? "고르기" : "Pick" }
    var decorInUse: String { ko ? "지금 쓰고 있어요" : "In use" }
    var decorClickToUse: String { ko ? "눌러서 꺼내기" : "Click to take it out" }
    func decorHelp(_ item: DigimonDecor, owned: Bool, inUse: Bool, points: Int) -> String {
        if inUse { return decorInUse }
        if owned { return decorClickToUse }
        return points >= item.price
            ? (ko ? "눌러서 \(item.price)점으로 사기 (지금 \(points)점)" : "Click to buy for \(item.price) points (you have \(points))")
            : (ko ? "\(item.price)점이 필요해요 (지금 \(points)점)" : "Needs \(item.price) points (you have \(points))")
    }
}
