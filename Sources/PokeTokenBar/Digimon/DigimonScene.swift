import AppKit
import Observation
import SwiftUI
import WebKit

/// One running pet scene (a WKWebView showing `DigimonSceneHTML`). Calls made before the page is
/// ready are queued and replayed in order.
@MainActor
final class DigimonScene: NSObject {
    enum Mode: String { case popover, desk }

    let mode: Mode
    let webView: WKWebView
    /// How many bugs one kill was worth (a big bug counts as several).
    var onBugDefeated: (Int) -> Void = { _ in }
    /// A golden bug was defeated: it drops a Digimental fragment (step 13).
    var onGoldenBug: () -> Void = {}
    /// A battle's last round played out: its result may be shown now.
    var onBattleDone: () -> Void = {}
    /// Desktop pet: where the Digimon was dropped, in scene units from the middle of the window.
    var onPetHome: (Double) -> Void = { _ in }
    /// Desk only: where the pet is drawn, in the web view's top-left based points.
    var onPetRect: (CGRect) -> Void = { _ in }

    private var ready = false
    private var queued: [String] = []
    private var sentSprites: Set<String> = []

    init(mode: Mode) {
        self.mode = mode
        let config = WKWebViewConfiguration()
        let relay = ScriptRelay()
        config.userContentController.add(relay, name: "app")
        config.userContentController.addUserScript(WKUserScript(
            source: "window.SCENE_MODE = '\(mode.rawValue)';", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")   // transparent page over the desktop
        super.init()
        relay.scene = self
        webView.loadHTMLString(DigimonSceneHTML.page, baseURL: nil)
    }

    func sprite(key: String, dataURI: String) {
        guard sentSprites.insert(key).inserted else { return }
        call("sprite", key, dataURI)
    }

    func apply(_ state: [String: Any]) { call("apply", state) }
    func command(_ cmd: [String: Any]) { call("cmd", cmd) }

    private func call(_ function: String, _ args: Any...) {
        let encoded = args.compactMap { arg -> String? in
            if let s = arg as? String {
                return (try? JSONSerialization.data(withJSONObject: [s])).flatMap { String(data: $0, encoding: .utf8) }
                    .map { String($0.dropFirst().dropLast()) }
            }
            return (try? JSONSerialization.data(withJSONObject: arg)).flatMap { String(data: $0, encoding: .utf8) }
        }
        guard encoded.count == args.count else { return }
        let js = "window.app && app.\(function)(\(encoded.joined(separator: ",")))"
        if ready { webView.evaluateJavaScript(js, completionHandler: nil) } else { queued.append(js) }
    }

    fileprivate func receive(_ body: Any) {
        guard let body = body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        switch cmd {
        case "ready":
            ready = true
            let pending = queued
            queued = []
            for js in pending { webView.evaluateJavaScript(js, completionHandler: nil) }
        case "bugDefeated":
            onBugDefeated((body["count"] as? NSNumber)?.intValue ?? 1)
            if (body["golden"] as? NSNumber)?.boolValue == true { onGoldenBug() }
        case "battleDone":
            onBattleDone()
        case "petHome":
            onPetHome((body["offset"] as? NSNumber)?.doubleValue ?? 0)
        case "petRect":
            let v = { (k: String) in (body[k] as? NSNumber)?.doubleValue ?? 0 }
            onPetRect(CGRect(x: v("x"), y: v("y"), width: v("w"), height: v("h")))
        default:
            break
        }
    }
}

/// Holds the scene weakly: WKUserContentController keeps its handlers alive.
@MainActor
private final class ScriptRelay: NSObject, WKScriptMessageHandler {
    weak var scene: DigimonScene?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        scene?.receive(message.body)
    }
}

/// Keeps every live scene (popover, desktop pet) in step with `DigimonStore`: it supplies sprites,
/// plays hatch/evolution/feeding events, and pushes the current look. Sprites are fetched once and
/// kept as PNG data so SwiftUI (evolution choices) can show them too.
@MainActor
@Observable
final class DigimonSceneHub {
    /// PNG data per scene key (species key, or "egg_<line>"): 64x64, standing on the bottom edge.
    private(set) var images: [String: Data] = [:]
    /// The same sprites cropped to their pixels, for SwiftUI (dex, choices). Observable so views
    /// update when a download finishes.
    private(set) var icons: [String: Data] = [:]

    @ObservationIgnored let digimon: DigimonStore
    @ObservationIgnored let sprites: DigimonSpriteStore
    @ObservationIgnored var language: AppLanguage = .ko
    @ObservationIgnored var sleeping = false
    /// "sleepy", "sick" or nil: how the pet behaves (see `mood(sleeping:hour:nightHours:limitFull:)`).
    @ObservationIgnored var mood: String?
    /// UserDefaults key for the Settings switch "Stay in place".
    static let stayInPlaceKey = "digimonStayInPlace"
    /// Per Mac: the desktop pet leaves its prop in storage (the popover scene still shows it).
    static let deskHidesPropKey = "digimonDeskHidesProp"
    private(set) var deskHidesProp = false
    /// The pet stays in the middle of every scene instead of walking around (Settings).
    private(set) var stayInPlace = false
    /// The desktop pet's size (Settings, saved per Mac). The desktop pet watches it.
    private(set) var deskSize: DeskPetSize = .medium
    @ObservationIgnored private var scenes: [WeakScene] = []
    @ObservationIgnored private var loading: [String: Task<Data?, Never>] = [:]
    /// Event playback runs one step at a time so an evolution never arrives before its sprite.
    @ObservationIgnored private var chain: Task<Void, Never>?
    /// Today's visits already walked through a live scene this run ("day|species"). A visit that
    /// came while no scene was showing plays when the next one opens.
    @ObservationIgnored private var playedVisits: Set<String> = []
    /// What happened since the popover last closed (step 33); nil while it is open. The popover tells it
    /// when it opens after a long while. Saved on every change, so a restart picks it up.
    @ObservationIgnored private(set) var away: DigimonAwayLog? { didSet { saveAway() } }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var clock: () -> Date = Date.init
    /// Seasonal decorations (step 33): on unless turned off in Settings (saved per Mac).
    private(set) var seasonal = true

    private struct WeakScene { weak var scene: DigimonScene? }

    init(digimon: DigimonStore, sprites: DigimonSpriteStore = DigimonSpriteStore(), defaults: UserDefaults = .standard) {
        self.digimon = digimon
        self.sprites = sprites
        self.defaults = defaults
        // The log the last run left (the popover was closed when it quit), or a new one from now.
        away = defaults.data(forKey: DigimonAwayLog.defaultsKey).flatMap { try? JSONDecoder().decode(DigimonAwayLog.self, from: $0) }
            ?? DigimonAwayLog(since: Date())
        saveAway()
        seasonal = defaults.object(forKey: DigimonSeason.decorationsKey) as? Bool ?? true
    }

    private func saveAway() {
        if let away, let data = try? JSONEncoder().encode(away) { defaults.set(data, forKey: DigimonAwayLog.defaultsKey) }
        else { defaults.removeObject(forKey: DigimonAwayLog.defaultsKey) }
    }

    /// The popover closed: start counting what happens until it opens again (step 33).
    func popoverClosed() { away = DigimonAwayLog(since: clock()) }

    /// Settings: seasonal decorations on or off (saved per Mac). Every scene follows at once.
    func setSeasonal(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: DigimonSeason.decorationsKey)
        guard on != seasonal else { return }
        seasonal = on
        refresh()
    }

    /// The lines the opening popover says about the time away, or nil (step 33).
    func awayStory(_ log: DigimonAwayLog?) -> [String]? {
        let now = clock(), t = DigimonText(language), catalog = digimon.engine.catalog
        return log?.story(now: now, holiday: DigimonSeason.holiday(now), text: t) { t.name(catalog.species($0)) }
    }

    /// Sick while a usage limit is full (it hurts more than being tired), sleepy in the small hours.
    /// Asleep (no usage for a while) shows no mood.
    nonisolated static func mood(sleeping: Bool, hour: Int, nightHours: Range<Int>, limitFull: Bool) -> String? {
        if sleeping { return nil }
        if limitFull { return "sick" }
        return nightHours.contains(hour) ? "sleepy" : nil
    }

    static func sceneKey(_ partner: DigimonPartner) -> String {
        partner.speciesKey ?? "egg_\(partner.lineID)"
    }

    var currentKey: String { Self.sceneKey(digimon.state.partner) }

    func register(_ scene: DigimonScene) {
        scenes.removeAll { $0.scene == nil }
        scenes.append(WeakScene(scene: scene))
        scene.onBugDefeated = { [weak self] count in
            self?.digimon.recordBugDefeated(count: count)
            self?.away?.bugs += max(0, count)
        }
        // An opening popover takes the time-away log: it tells it after the visits (step 33).
        let log = scene.mode == .popover ? away : nil
        if scene.mode == .popover { away = nil }
        scene.onGoldenBug = { [weak self] in self?.digimon.recordGoldenBug() }
        scene.onBattleDone = { [weak self] in self?.battleInPlay = false }
        enqueue { hub in
            let key = hub.currentKey
            if let data = await hub.image(for: key) { scene.sprite(key: key, dataURI: Self.dataURI(data)) }
            scene.apply(hub.sceneState())
            for visit in hub.digimon.visitorsToday where !hub.playedVisits.contains(hub.visitID(visit.species)) {
                await hub.playVisit(visit.species, tier: visit.tier, firstSeen: visit.firstSeen, gift: visit.gift != nil, in: [scene])
            }
            if let lines = hub.awayStory(log) { scene.command(["type": "tell", "lines": lines]) }
        }
    }

    /// The scene's evolve command. `golden`: an armor evolution with a golden Digimental (step 16)
    /// adds a golden sparkle.
    nonisolated static func evolveCommand(key: String, golden: Bool, title: String? = nil) -> [String: Any] {
        var cmd: [String: Any] = golden ? ["type": "evolve", "key": key, "golden": true] : ["type": "evolve", "key": key]
        if let title { cmd["title"] = title }
        return cmd
    }

    /// How long an evolution plays in the scene, its build-up and its title (the scene's EVOLVE_BUILD +
    /// EVOLVE_REVEAL, and the hop after): what comes after it waits that long (step 30).
    nonisolated static let evolutionSeconds = 4.8

    /// How long a graduation plays (the scene's GRAD_BYE + GRAD_FORM per form + GRAD_RISE, and a little more).
    nonisolated static func graduationSeconds(_ forms: Int) -> Double { 1.4 + 0.45 * Double(forms) + 2.2 + 0.4 }

    /// Play what just happened in every scene, then show the current look.
    func play(_ events: [DigimonEvent], fed: Bool) {
        away?.record(events)
        guard !events.isEmpty || fed else { return }
        enqueue { hub in
            if fed { hub.broadcast(["type": "feed"]) }
            let words = DigimonText(hub.language), names = hub.digimon.engine.catalog
            let name = { (key: String) in words.name(names.species(key)) }
            for event in events {
                let target: String?
                var golden = false
                // The new form's name across the top as it appears (step 30).
                var title: String?
                switch event {
                case .hatched(let species): target = species; title = words.hatchedBanner(name(species))
                case .evolved(_, let to): target = to; title = words.evolvedBanner(name(to))
                case .newEgg(let line): target = "egg_\(line)"
                case .graduated(_, let path):
                    // A send-off before it turns back into an egg (step 31): the forms it grew through flash by,
                    // then its title. Their sprites first, so each can show.
                    let forms = path.orderedUnique()
                    for key in forms {
                        if let data = await hub.image(for: key) { hub.liveScenes.forEach { $0.sprite(key: key, dataURI: Self.dataURI(data)) } }
                    }
                    hub.broadcast(["type": "graduate", "path": forms, "say": words.farewellSay,
                                   "title": words.graduatedBanner(path.last.map(name) ?? "")])
                    try? await Task.sleep(for: .seconds(Self.graduationSeconds(forms.count)))
                    target = nil
                case .jogressed(_, let partner, let to):
                    // The friend's Digimon walks in and both merge, then the evolution plays.
                    if let data = await hub.image(for: partner) {
                        hub.liveScenes.forEach { $0.sprite(key: partner, dataURI: Self.dataURI(data)) }
                        hub.broadcast(["type": "jogress", "partner": partner])
                        try? await Task.sleep(for: .seconds(2.2))
                    }
                    target = to
                    title = words.evolvedBanner(name(to))
                case .visited(let species, let tier, let firstSeen):
                    let gift = hub.digimon.visitorsToday.last { $0.species == species }?.gift != nil
                    await hub.playVisit(species, tier: tier, firstSeen: firstSeen, gift: gift, in: hub.liveScenes)
                    target = nil
                case .stampCardFull, .digimentalMade, .goldenDigimental:
                    hub.broadcast(["type": "jump"])
                    target = nil
                case .fragmentFound: target = nil   // the scene already showed the golden bug or the gift
                case .choiceOffered, .jogressOffered, .armorOffered, .charmUsed: target = nil
                case .lineCompleted(let lineID):
                    // After the evolution that completed it: a jump, hearts and its word (step 26).
                    let t = DigimonText(hub.language), catalog = hub.digimon.engine.catalog
                    try? await Task.sleep(for: .seconds(Self.evolutionSeconds))
                    hub.broadcast(["type": "jump"])
                    hub.broadcast(["type": "lineDone",
                                   "text": t.lineCompletedSay(catalog.lines[lineID].map { t.lineName($0, catalog: catalog) } ?? "")])
                    try? await Task.sleep(for: .seconds(1.2))
                    target = nil
                case .armorEvolved(_, let to, let digimental):
                    target = to   // the usual evolution, into the Armor; a golden one with a golden sparkle
                    golden = digimental.isGolden
                    title = words.evolvedBanner(name(to))
                }
                guard let target, let data = await hub.image(for: target) else { continue }
                hub.liveScenes.forEach { $0.sprite(key: target, dataURI: Self.dataURI(data)) }
                hub.broadcast(Self.evolveCommand(key: target, golden: golden, title: title))
            }
            hub.pushState()
        }
    }

    /// Settings: stay in place (saved per Mac) or walk around. Every scene follows at once.
    func setDeskSize(_ size: DeskPetSize, defaults: UserDefaults = .standard) {
        defaults.set(size.rawValue, forKey: DeskPetSize.defaultsKey)
        guard size != deskSize else { return }
        deskSize = size
    }

    /// The prop on the desktop pet or not (saved per Mac). Every scene follows at once.
    func setDeskHidesProp(_ hides: Bool, defaults: UserDefaults = .standard) {
        defaults.set(hides, forKey: Self.deskHidesPropKey)
        guard hides != deskHidesProp else { return }
        deskHidesProp = hides
        refresh()
    }

    func setStayInPlace(_ still: Bool, defaults: UserDefaults = .standard) {
        defaults.set(still, forKey: Self.stayInPlaceKey)
        guard still != stayInPlace else { return }
        stayInPlace = still
        refresh()
    }

    /// Re-send the current look (sleep, language, or a change with no event).
    func refresh() {
        enqueue { hub in
            let key = hub.currentKey
            if let data = await hub.image(for: key) {
                hub.liveScenes.forEach { $0.sprite(key: key, dataURI: Self.dataURI(data)) }
            }
            hub.pushState()
        }
    }

    func broadcast(_ cmd: [String: Any]) { liveScenes.forEach { $0.command(cmd) } }

    /// A battle is playing in the scenes: the home keeps its result until the last round (the result is
    /// decided before the battle plays, and showing it at once gave the ending away). Ends when a scene
    /// says so, when the battle cannot play, or after `battleRevealAfter` in case no scene plays it.
    private(set) var battleInPlay = false
    @ObservationIgnored private var battleSerial = 0
    @ObservationIgnored var battleRevealAfter: Duration = .seconds(30)

    /// Play a battle (already decided) in every scene: the foe walks in and the moves fly.
    func playBattle(foe: String, result: BattleResult) {
        battleSerial += 1
        let serial = battleSerial
        battleInPlay = true
        Task { @MainActor [weak self, wait = battleRevealAfter] in
            try? await Task.sleep(for: wait)
            if self?.battleSerial == serial { self?.battleInPlay = false }
        }
        enqueue { hub in
            guard !hub.liveScenes.isEmpty, let data = await hub.image(for: foe) else {
                if hub.battleSerial == serial { hub.battleInPlay = false }
                return
            }
            hub.liveScenes.forEach { $0.sprite(key: foe, dataURI: Self.dataURI(data)) }
            let rounds: [[String: Any]] = result.rounds.map { ["a": $0.attacker == .me ? "me" : "foe", "hit": $0.hit] }
            let foeStage = hub.digimon.engine.catalog.species(foe)?.level.order ?? 4
            hub.broadcast(["type": "battle", "foe": foe, "foeStage": foeStage, "won": result.won, "rounds": rounds])
        }
    }

    /// A visitor walks in, greets the pet and leaves. Not marked as played while no scene shows it.
    private func playVisit(_ species: String, tier: VisitorTier, firstSeen: Bool, gift: Bool,
                           in scenes: [DigimonScene]) async {
        guard !scenes.isEmpty, let data = await image(for: species) else { return }
        playedVisits.insert(visitID(species))
        let t = DigimonText(language)
        let name = t.name(digimon.engine.catalog.species(species))
        // The holiday's special visitor greets with the day (step 33).
        let now = clock()
        let holidayGuest = DigimonSeason.bringsVisitor(now) && digimon.visitorsToday.contains { $0.species == species && $0.special }
        // A regular greets by how often it has come, and leaves its keepsake on the third and fifth visit (step 34).
        let today = digimon.visitorsToday.last { $0.species == species }
        let regular = t.visitorGreeting(name, firstSeen: firstSeen, visit: today?.visitNumber ?? 0)
        let crowned = today?.size.map { t.crownedGreeting(name, $0) }
        let greet = holidayGuest ? DigimonSeason.holiday(now).map(t.holidayGreeting) ?? regular : crowned ?? regular
        let keepsake = today?.keepsake.map { DigimonKeepsake.Kind(rawValue: $0) }
        scenes.forEach {
            $0.sprite(key: species, dataURI: Self.dataURI(data))
            $0.command(["type": "visit", "visitor": species, "tier": tier.rawValue, "fresh": firstSeen,
                        "greet": greet, "gift": gift || keepsake != nil,
                        "giftText": keepsake.map { t.keepsakeCallout($0) } ?? t.giftCallout,
                        "size": today?.size?.rawValue ?? NSNull(), "scale": today?.size?.scale ?? 1])
        }
    }

    private func visitID(_ species: String) -> String { "\(digimon.state.luck?.day ?? "")|\(species)" }

    /// The sprite for a scene key, downloaded on first use. nil while offline and not cached.
    func image(for key: String) async -> Data? {
        if let data = images[key] { return data }
        if let running = loading[key] { return await running.value }
        let task = Task { [sprites, digimon] () -> Data? in
            if key.hasPrefix("egg_") {
                let line = String(key.dropFirst(4))
                return DigimonEggArt.png(size: 64, hex: digimon.engine.catalog.lines[line]?.eggColorHex ?? "999999")
            }
            guard let species = digimon.engine.catalog.species(key) else { return nil }
            return await sprites.largeSprite(file: species.vbSprite)
        }
        loading[key] = task
        let data = await task.value
        loading[key] = nil
        if let data {
            images[key] = data
            icons[key] = PixelArt.bitmap(from: data).map(PixelArt.trimmed).flatMap(PixelArt.image).flatMap(PixelArt.png) ?? data
        }
        return data
    }

    // MARK: Private

    private var liveScenes: [DigimonScene] {
        scenes.removeAll { $0.scene == nil }
        return scenes.compactMap(\.scene)
    }

    // MARK: Hand care (step 25)

    /// How often the user may feed it or throw it a ball before it says it has had enough: `max` in `window`.
    /// Nothing is earned by either, so this only keeps it from turning into a button to mash.
    struct CareLimit {
        static let window: TimeInterval = 600
        static let max = 3
        private(set) var times: [Date] = []
        /// Records one and says whether it was allowed.
        mutating func record(_ now: Date) -> Bool {
            times = times.filter { now.timeIntervalSince($0) < Self.window }
            guard times.count < Self.max else { return false }
            times.append(now)
            return true
        }
    }
    @ObservationIgnored private var feeds = CareLimit()
    @ObservationIgnored private var tosses = CareLimit()

    /// A piece of meat for it, in every scene (they all show the same Digimon). Full: it says so instead.
    func handFeed(now: Date = Date()) {
        let ok = feeds.record(now), t = DigimonText(language)
        var cmd: [String: Any] = ["type": "treat", "full": !ok, "text": ok ? t.treatYum : t.treatFull]
        if ok { surprise(&cmd, t) }
        broadcast(cmd)
    }

    /// A ball thrown in for it. Tired of it: it says so instead.
    func throwBall(now: Date = Date()) {
        let ok = tosses.record(now), t = DigimonText(language)
        var cmd: [String: Any] = ["type": "toss", "tired": !ok, "text": ok ? t.tossAgain : t.tossTired]
        if ok { surprise(&cmd, t) }
        broadcast(cmd)
    }

    /// A treat or a ball may surprise it at the end instead of the hearts (step 28).
    private func surprise(_ cmd: inout [String: Any], _ t: DigimonText) {
        let result = digimon.touchSurprise(.care)
        if result.surprised { cmd["surprise"] = t.surprisedText(result) }
    }

    /// A decoration tried on in the shop (step 22): shown in the scenes, not saved. nil when none.
    private(set) var previewing: DigimonDecor?

    /// Tries a decoration on in every scene (nil takes it off). Nothing is saved.
    func setPreview(_ item: DigimonDecor?) {
        guard item != previewing else { return }
        previewing = item
        refresh()
    }

    /// What every scene is told about the current look (internal for tests).
    func sceneState() -> [String: Any] {
        let partner = digimon.state.partner
        var state: [String: Any] = ["key": currentKey, "line": partner.lineID, "stage": partner.level.order,
                                    "sleeping": sleeping, "lang": language == .ko ? "ko" : "en"]
        state["mood"] = mood ?? NSNull()
        state["still"] = stayInPlace
        // The day's fortune: more bugs, or shooting stars on a meteor shower.
        state["fortune"] = digimon.todayLuck?.fortune.rawValue ?? NSNull()
        // How often a bug is golden (it drops a Digimental fragment), and what the pet says then.
        state["golden"] = DigimentalRules.goldenBugChance(digimon.todayLuck?.fortune)
        state["goldenText"] = DigimonText(language).goldenCallout
        // The line's egg color, for the fire of lines without their own colors.
        state["lineColor"] = digimon.engine.catalog.lines[partner.lineID]?.eggColorHex ?? NSNull()
        // Decorations from the surprise shop (step 19): the popover's backdrop, the prop on the ground.
        let shop = digimon.state.shop
        let backdrop = previewing?.slot == .backdrop ? previewing : shop?.backdrop
        let prop = previewing?.slot == .prop ? previewing : shop?.prop
        state["backdrop"] = backdrop?.rawValue ?? NSNull()
        state["prop"] = prop?.rawValue ?? NSNull()
        state["propOnDesk"] = !deskHidesProp
        // The way it leans (step 30): motes in the leading attribute's color and, now and then, a word about
        // the habit behind it. None for an egg or an Ultimate (no leaning), and never the attribute's name.
        let lead = digimon.tendencies.first(where: \.leading)?.attribute
        state["aura"] = lead?.rawValue ?? NSNull()
        state["auraSay"] = lead.map { DigimonText(language).auraSay($0) } ?? NSNull()
        // Cared for this stage (step 31): now and then a little happy hop with a heart.
        state["cared"] = digimon.state.partner.speciesKey != nil && digimon.state.partner.stageSignals.care >= 3
        // Step 33: the winter festival (snow, a tree, a hat on the holidays) unless turned off, and the ground
        // that grows with the dex, a flower per completed line.
        let now = clock()
        state["winter"] = seasonal && DigimonSeason.isWinterFestival(now)
        state["holiday"] = seasonal ? (DigimonSeason.holiday(now)?.rawValue ?? NSNull()) : NSNull()
        state["garden"] = DigimonGarden.level(raised: digimon.state.dex.count)
        state["flowers"] = DigimonGarden.flowers(lines: digimon.lines, dex: digimon.state.dex)
        return state
    }

    private func pushState() {
        let state = sceneState()
        liveScenes.forEach { $0.apply(state) }
    }

    private func enqueue(_ step: @escaping @MainActor (DigimonSceneHub) async -> Void) {
        let previous = chain
        chain = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await step(self)
        }
    }

    private static func dataURI(_ data: Data) -> String {
        "data:image/png;base64," + data.base64EncodedString()
    }
}

/// The popover's pet scene. The web view is created per popover opening and dropped on close.
@MainActor
struct DigimonSceneView: NSViewRepresentable {
    let hub: DigimonSceneHub

    final class Coordinator {
        var scene: DigimonScene?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let scene = DigimonScene(mode: .popover)
        context.coordinator.scene = scene
        hub.register(scene)
        return scene.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
