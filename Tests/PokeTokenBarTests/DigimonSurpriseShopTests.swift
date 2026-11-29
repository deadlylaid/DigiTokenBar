import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Step 19 (docs/digimon/step19-surprise-shop.md, user decisions 2026-11-29): surprise points buy an
/// evolution charm (10 points, +0.5 to its attribute in the next chance evolution, used up only by a
/// draw it changes) and decorations (backdrops for the popover scene, props for every scene).
final class DigimonSurpriseShopTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }()
    private lazy var engine = EvolutionEngine(calendar: calendar)
    /// Every allowed route open (no card), to look at the draw itself.
    private lazy var tendencyEngine: EvolutionEngine = {
        var growth = GrowthRules.standard
        growth.cardConditions = false
        return EvolutionEngine(growth: growth, calendar: calendar)
    }()

    private func date(day: Int, hour: Int = 14) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    private func withPoints(_ points: Int, _ s: DigimonState = .newEgg(lineID: "agumon")) -> DigimonState {
        var s = s
        var luck = LuckBook()
        luck.surprise = points
        s.luck = luck
        return s
    }

    /// Agumon (Vaccine) in a timed stage, coding more at night than usual: a fork of several attributes.
    private func agumon(player: String, charm: DigimonAttribute? = nil) -> DigimonState {
        var s = DigimonState.newEgg(lineID: "agumon")
        s.partner.speciesKey = "agumon"
        s.partner.level = .child
        s.partner.path = ["agumon"]
        s.partner.stageStartedAt = date(day: 1)
        s.playerID = player
        s.lifetimeSignals = GrowthSignals(tokens: 1_000, nightTokens: 200)
        s.partner.stageSignals = GrowthSignals(tokens: 1_000, nightTokens: 800)
        if let charm { s.shop = ShopBook(charm: charm) }
        return s
    }

    private func attributes(_ options: [String]) -> Set<DigimonAttribute> {
        Set(options.compactMap { DigimonCatalog.mvp.species($0)?.attribute })
    }

    // MARK: Charm

    func testACharmCostsTenPointsAndOnlyOneWaitsAtATime() {
        var s = withPoints(25)
        XCTAssertTrue(engine.buyCharm(&s, .virus))
        XCTAssertEqual(s.luck?.surprise, 15)
        XCTAssertEqual(s.shop?.charm, .virus)
        XCTAssertFalse(engine.buyCharm(&s, .data), "one at a time")
        XCTAssertEqual(s.luck?.surprise, 15, "a refused purchase spends nothing")
        XCTAssertEqual(s.shop?.charm, .virus)

        var poor = withPoints(9)
        XCTAssertFalse(engine.buyCharm(&poor, .vaccine))
        XCTAssertEqual(poor.luck?.surprise, 9)
        XCTAssertNil(poor.shop?.charm)

        var unknown = withPoints(30)
        XCTAssertFalse(engine.buyCharm(&unknown, .unknown), "Unknown is not an attribute the user steers")
        XCTAssertEqual(unknown.luck?.surprise, 30)
    }

    func testTheCharmAddsItsBonusToItsAttributeOnly() {
        let plain = agumon(player: "p")
        let charmed = agumon(player: "p", charm: .virus)
        let options = tendencyEngine.growthOptions(for: plain, at: date(day: 2))
        XCTAssertTrue(attributes(options).contains(.virus) && attributes(options).count > 1, "a fork with a Virus route")
        for key in options {
            let virus = DigimonCatalog.mvp.species(key)?.attribute == .virus
            XCTAssertEqual(tendencyEngine.drawWeight(key, for: charmed) - tendencyEngine.drawWeight(key, for: plain),
                           virus ? 0.5 : 0, accuracy: 1e-9, key)
        }
    }

    /// The bonus shows in what grows: over many players the Virus share rises to what the weights say.
    func testTheCharmTiltsTheDrawTowardItsAttribute() {
        let options = tendencyEngine.growthOptions(for: agumon(player: "p"), at: date(day: 2))
        func virusShare(_ charm: DigimonAttribute?) -> Double {
            var n = 0
            for i in 0..<4_000 {
                let s = agumon(player: "player-\(i)", charm: charm)
                if DigimonCatalog.mvp.species(tendencyEngine.drawEvolution(from: options, for: s))?.attribute == .virus { n += 1 }
            }
            return Double(n) / 4_000
        }
        let charmed = agumon(player: "p", charm: .virus)
        let weights = options.map { tendencyEngine.drawWeight($0, for: charmed) }
        let expected = zip(options, weights).filter { DigimonCatalog.mvp.species($0.0)?.attribute == .virus }
            .map(\.1).reduce(0, +) / weights.reduce(0, +)
        let with = virusShare(.virus), without = virusShare(nil)
        XCTAssertEqual(with, expected, accuracy: 0.03)
        XCTAssertGreaterThan(with, without + 0.05, "with \(with), without \(without)")
    }

    func testAChanceEvolutionUsesTheCharmUp() throws {
        var s = agumon(player: "grow", charm: .virus)
        let open = tendencyEngine.growthOptions(for: s, at: date(day: 2))
        let expected = tendencyEngine.drawEvolution(from: open, for: s)
        s.partner.stageExp = tendencyEngine.growth.threshold(for: .child)
        let events = tendencyEngine.settle(&s, at: date(day: 2))
        XCTAssertEqual(Array(events.prefix(2)), [.charmUsed(.virus), .evolved(from: "agumon", to: expected)])
        XCTAssertNil(s.shop?.charm)
    }

    /// A charm is used up only by a draw it changes: an evolution without its attribute, one with only
    /// its attribute, a single route, an earned hidden evolution or an untimed stage leave it waiting.
    func testAnEvolutionTheCharmCannotChangeLeavesItWaiting() throws {
        let options = tendencyEngine.growthOptions(for: agumon(player: "p"), at: date(day: 2))
        let absent = try XCTUnwrap(ShopRules.charmAttributes.first { !attributes(options).contains($0) },
                                   "the setup needs an attribute none of Agumon's routes has")
        var missing = agumon(player: "p", charm: absent)
        XCTAssertFalse(tendencyEngine.charmApplies(absent, to: options, for: missing))
        missing.partner.stageExp = tendencyEngine.growth.threshold(for: .child)
        let events = tendencyEngine.settle(&missing, at: date(day: 2))
        XCTAssertTrue(events.contains { if case .evolved = $0 { return true } else { return false } })
        XCTAssertFalse(events.contains(.charmUsed(absent)))
        XCTAssertEqual(missing.shop?.charm, absent, "kept for the next evolution")

        let s = agumon(player: "p", charm: .vaccine)
        let vaccineOnly = options.filter { DigimonCatalog.mvp.species($0)?.attribute == .vaccine }
        XCTAssertFalse(vaccineOnly.isEmpty)
        XCTAssertFalse(tendencyEngine.charmApplies(.vaccine, to: vaccineOnly, for: s), "only its attribute: no difference")
        XCTAssertFalse(tendencyEngine.charmApplies(.vaccine, to: [options[0]], for: s), "one route")
        var untimed = s
        untimed.partner.stageStartedAt = nil
        XCTAssertFalse(tendencyEngine.charmApplies(.vaccine, to: options, for: untimed), "an untimed stage takes the best")
        XCTAssertTrue(tendencyEngine.charmApplies(.vaccine, to: options, for: s), "the real fork does use it")

        var hidden = DigimonState.newEgg(lineID: "agumon")
        hidden.partner.speciesKey = "metalgreymon"
        hidden.partner.level = .perfect
        hidden.partner.path = ["metalgreymon"]
        hidden.partner.stageStartedAt = date(day: 1)
        for _ in 0..<20 { engine.recordBugDefeated(&hidden) }
        hidden.shop = ShopBook(charm: .virus)
        let hiddenOptions = tendencyEngine.growthOptions(for: hidden, at: date(day: 2))
        XCTAssertTrue(hiddenOptions.contains("blitzgreymon"))
        XCTAssertFalse(tendencyEngine.charmApplies(.virus, to: hiddenOptions, for: hidden), "an earned hidden evolution is certain")
    }

    // MARK: Decorations

    func testADecorationIsBoughtOnceKeptAndSwitchedForFree() {
        var s = withPoints(40)
        XCTAssertTrue(engine.buyDecor(&s, .sunset))
        XCTAssertEqual(s.luck?.surprise, 25)
        XCTAssertEqual(s.shop?.owned, [.sunset])
        XCTAssertEqual(s.shop?.backdrop, .sunset, "a new one goes in use")
        XCTAssertFalse(engine.buyDecor(&s, .sunset), "owned already")
        XCTAssertEqual(s.luck?.surprise, 25)
        XCTAssertFalse(engine.buyDecor(&s, .digital), "40 points needed, 25 held")
        XCTAssertEqual(s.luck?.surprise, 25)

        XCTAssertTrue(engine.buyDecor(&s, .plant))
        XCTAssertEqual(s.luck?.surprise, 10)
        XCTAssertEqual(s.shop?.prop, .plant)
        XCTAssertEqual(s.shop?.backdrop, .sunset, "a prop leaves the backdrop alone")

        XCTAssertTrue(engine.useDecor(&s, nil, in: .backdrop))
        XCTAssertNil(s.shop?.backdrop)
        XCTAssertTrue(engine.useDecor(&s, .sunset, in: .backdrop))
        XCTAssertEqual(s.shop?.backdrop, .sunset)
        XCTAssertFalse(engine.useDecor(&s, .night, in: .backdrop), "not owned")
        XCTAssertFalse(engine.useDecor(&s, .plant, in: .backdrop), "a prop is not a backdrop")
        XCTAssertEqual(s.shop?.backdrop, .sunset)
        XCTAssertEqual(s.luck?.surprise, 10, "switching is free")
    }

    func testEveryPriceIsInTheRangeTheUserPicked() {
        for item in DigimonDecor.allCases { XCTAssertTrue((15...40).contains(item.price), "\(item)") }
        XCTAssertEqual(DigimonDecor.all(.backdrop).count, 4)
        XCTAssertEqual(DigimonDecor.all(.prop).count, 4)
    }

    // MARK: Saves

    func testTheShopDecodesLenientlyAndRoundTrips() throws {
        let odd = #"{"charm":"mystery","owned":["sunset","rainbow","plant"],"backdrop":"rainbow","prop":"sunset"}"#
        let book = try JSONDecoder().decode(ShopBook.self, from: Data(odd.utf8))
        XCTAssertNil(book.charm, "an unknown charm is dropped")
        XCTAssertEqual(book.owned, [.sunset, .plant])
        XCTAssertNil(book.backdrop, "unknown")
        XCTAssertNil(book.prop, "a backdrop in the prop slot")

        let wrongType = #"{"charm":3,"owned":"plant"}"#
        let lenient = try JSONDecoder().decode(ShopBook.self, from: Data(wrongType.utf8))
        XCTAssertEqual(lenient, ShopBook())

        let full = ShopBook(charm: .data, owned: [.night, .tent], backdrop: .night, prop: .tent)
        XCTAssertEqual(try JSONDecoder().decode(ShopBook.self, from: JSONEncoder().encode(full)), full)

        var state = DigimonState.newEgg(lineID: "agumon")
        state.shop = full
        let decoded = try JSONDecoder().decode(DigimonState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.shop, full)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        old.removeValue(forKey: "shop")
        XCTAssertNil(try JSONDecoder().decode(DigimonState.self, from: JSONSerialization.data(withJSONObject: old)).shop,
                     "a save from before the shop opens")
    }

    func testAnImportedSaveCannotUseADecorationItDoesNotOwn() throws {
        var state = DigimonState.newEgg(lineID: "agumon")
        state.shop = ShopBook(charm: .virus, owned: [.plant], backdrop: .digital, prop: .plant)
        let clean = try DigimonSaveIO.sanitized(state, catalog: engine.catalog, growth: engine.growth)
        XCTAssertNil(clean.shop?.backdrop)
        XCTAssertEqual(clean.shop?.prop, .plant)
        XCTAssertEqual(clean.shop?.charm, .virus)
    }
}

/// The store and the scenes: a purchase saves, refreshes every scene, and the scene state carries it.
@MainActor
final class DigimonSurpriseShopStoreTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("shop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testBuyingADecorationSavesItAndRefreshesTheScenes() throws {
        let url = dir.appendingPathComponent("digimon-state.json")
        var seed = DigimonState.newEgg(lineID: "agumon")
        var luck = LuckBook()
        luck.surprise = 50
        seed.luck = luck
        try JSONEncoder().encode(DigimonStore.Saved(digimon: seed)).write(to: url)
        let store = DigimonStore(fileURL: url, clock: { Date() })
        var refreshed = 0
        store.onLookChanged = { refreshed += 1 }
        let hub = DigimonSceneHub(digimon: store)
        XCTAssertTrue(hub.sceneState()["backdrop"] is NSNull)

        XCTAssertTrue(store.buyDecor(.night))
        XCTAssertEqual(refreshed, 1)
        XCTAssertEqual(store.surprisePoints, 30)
        XCTAssertEqual(hub.sceneState()["backdrop"] as? String, "night")
        store.useDecor(.night, in: .backdrop)
        XCTAssertEqual(refreshed, 1, "nothing changed, no refresh")
        XCTAssertTrue(store.buyDecor(.lantern))
        XCTAssertEqual(hub.sceneState()["prop"] as? String, "lantern")
        store.useDecor(nil, in: .backdrop)
        XCTAssertEqual(refreshed, 3)
        XCTAssertTrue(hub.sceneState()["backdrop"] is NSNull)

        XCTAssertTrue(store.buyCharm(.data))
        XCTAssertFalse(store.canBuyCharm)
        XCTAssertEqual(store.surprisePoints, 0)

        let reopened = DigimonStore(fileURL: url, clock: { Date() })
        XCTAssertEqual(reopened.shop, ShopBook(charm: .data, owned: [.night, .lantern], backdrop: nil, prop: .lantern))
    }
}

/// The shop tab (step 22): a decoration is tried on in the scenes without being saved, and the tab shows a
/// dot only when the points grew enough for something new since the shop was last open.
@MainActor
final class DigimonShopTabTests: XCTestCase {
    private var dir: URL!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("shoptab-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "shoptab-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func store(points: Int, shop: ShopBook? = nil) throws -> DigimonStore {
        var seed = DigimonState.newEgg(lineID: "agumon")
        var luck = LuckBook()
        luck.surprise = points
        seed.luck = luck
        seed.shop = shop
        let url = dir.appendingPathComponent("digimon-state-\(UUID().uuidString).json")
        try JSONEncoder().encode(DigimonStore.Saved(digimon: seed)).write(to: url)
        return DigimonStore(fileURL: url, clock: { Date() })
    }

    func testATriedOnDecorationShowsInTheScenesWithoutBeingSaved() throws {
        let st = try store(points: 50, shop: ShopBook(owned: [.sunset], backdrop: .sunset))
        let hub = DigimonSceneHub(digimon: st)
        let saved = st.state
        hub.setPreview(.night)
        XCTAssertEqual(hub.sceneState()["backdrop"] as? String, "night", "tried on")
        XCTAssertEqual(st.state, saved, "nothing saved, nothing spent")
        hub.setPreview(.lantern)
        XCTAssertEqual(hub.sceneState()["backdrop"] as? String, "sunset", "one at a time: the backdrop is back")
        XCTAssertEqual(hub.sceneState()["prop"] as? String, "lantern")
        hub.setPreview(nil)
        XCTAssertEqual(hub.sceneState()["backdrop"] as? String, "sunset")
        XCTAssertTrue(hub.sceneState()["prop"] is NSNull, "taken off")
        XCTAssertEqual(st.surprisePoints, 50)
    }

    func testTheDesktopSwitchIsSavedPerMacAndSentToTheScenes() throws {
        let st = try store(points: 0, shop: ShopBook(owned: [.tent], prop: .tent))
        let hub = DigimonSceneHub(digimon: st)
        XCTAssertEqual(hub.sceneState()["propOnDesk"] as? Bool, true, "on by default")
        hub.setDeskHidesProp(true, defaults: defaults)
        XCTAssertTrue(defaults.bool(forKey: DigimonSceneHub.deskHidesPropKey))
        XCTAssertEqual(hub.sceneState()["propOnDesk"] as? Bool, false)
        XCTAssertEqual(hub.sceneState()["prop"] as? String, "tent", "still in use: the popover shows it")
        XCTAssertEqual(st.shop.prop, .tent, "the save is untouched")
    }

    func testTheTabDotShowsOnlyForNewPointsThatBuySomething() throws {
        let st = try store(points: 18)
        XCTAssertEqual(st.cheapestShopNews, ShopRules.charmCost)
        XCTAssertTrue(st.shopHasNews(defaults: defaults), "18 points buy a charm or a 15-point decoration")
        st.markShopSeen(defaults: defaults)
        XCTAssertFalse(st.shopHasNews(defaults: defaults), "seen")

        let poor = try store(points: 8)
        XCTAssertFalse(poor.shopHasNews(defaults: defaults), "8 points buy only a fragment, which is not news")

        let rich = try store(points: 25, shop: ShopBook(charm: .virus, owned: Set(DigimonDecor.allCases)))
        XCTAssertEqual(rich.cheapestShopNews, DigimentalRules.goldenTradeCost, "everything owned and a charm waiting: only a golden one")
        XCTAssertFalse(rich.shopHasNews(defaults: defaults))
    }
}

/// The decorations in the real scene script: each backdrop paints the popover's sky and makes a dark
/// one a dark scene; the desktop pet has no backdrop; each prop stands on the ground in both scenes.
@MainActor
final class DigimonSceneDecorTests: XCTestCase {
    private func js(_ scene: DigimonScene, _ code: String) async throws -> Any? {
        try await scene.webView.evaluateJavaScript(code)
    }

    private func blockSprite() throws -> String {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: 64, height: 64).fill()
        NSColor.systemGreen.setFill()
        NSRect(x: 20, y: 0, width: 24, height: 26).fill()
        NSGraphicsContext.restoreGraphicsState()
        return "data:image/png;base64," + (try XCTUnwrap(rep.representation(using: .png, properties: [:]))).base64EncodedString()
    }

    private func scene(_ mode: DigimonScene.Mode, _ body: (DigimonScene) async throws -> Void) async throws {
        let scene = DigimonScene(mode: mode)
        let size = mode == .desk ? NSSize(width: 440, height: 180) : NSSize(width: 360, height: 168)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(origin: .zero, size: size)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        scene.sprite(key: "agumon", dataURI: try blockSprite())
        scene.apply(["key": "agumon", "line": "agumon", "stage": 3, "sleeping": false, "lang": "ko",
                     "lineColor": "ff8a2a"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await js(scene, "typeof pet !== 'undefined' && !!pet")) as? Bool ?? false
        }
        XCTAssertTrue(ready, "the scene did not start")
        // A quiet scene with the pet on the right, away from where props stand.
        _ = try await js(scene, """
        window.quiet = () => {
          S.still = true; pet.bug = null; pet.bugIn = 1e9; pet.guests = []; pet.guest = null; pet.chip = null;
          pet.fight = null; pet.parts = []; pet.callout = null; pet.act = null; pet.stars = [];
          pet.enter('idle', {dur: 1e9}); pet.x = pet.worldW - 70;
        };
        window.painted = (x, y, w, h) => {
          const k = pet.scale * DPR, d = pet.ctx.getImageData(Math.round(x * k), Math.round(y * k), Math.max(1, Math.round(w * k)), Math.max(1, Math.round(h * k))).data;
          let n = 0; for (let i = 3; i < d.length; i += 4) if (d[i] > 0) n++; return n;
        };
        true
        """)
        try await body(scene)
    }

    func testEachBackdropPaintsThePopoverSkyAndDarkOnesMakeADarkScene() async throws {
        try await scene(.popover) { scene in
            let themeDark = try await js(scene, "mq.matches") as? Bool ?? false
            for bg in DigimonDecor.all(.backdrop).map(\.rawValue) {
                // The same frame without and with the backdrop (the pet stands in the sky's lower part).
                let r = try await js(scene, """
                (() => { quiet(); const sky = () => painted(0, 0, pet.worldW, pet.worldH * .78);
                  app.apply({backdrop: null}); pet.draw(); const plain = sky();
                  app.apply({backdrop: '\(bg)'}); pet.draw();
                  return JSON.stringify({sky: sky() - plain, data: document.body.dataset.bg || null, dark: isDark()}); })()
                """) as? String
                let o = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(r).utf8)) as? [String: Any])
                XCTAssertGreaterThan(o["sky"] as? Int ?? 0, 10, "\(bg) paints its sky: \(o)")
                XCTAssertEqual(o["data"] as? String, bg)
                XCTAssertEqual(o["dark"] as? Bool, themeDark || bg == "night" || bg == "digital", bg)
            }
            let cleared = try await js(scene, "app.apply({backdrop: null}); [document.body.dataset.bg || null, isDark() === mq.matches]") as? [Any]
            XCTAssertTrue(cleared?.first is NSNull)
            XCTAssertEqual(cleared?.last as? Bool, true)
        }
    }

    func testTheDesktopPetHasNoBackdrop() async throws {
        try await scene(.desk) { scene in
            let r = try await js(scene, "quiet(); app.apply({backdrop: 'night'}); pet.draw(); [painted(0, 0, pet.worldW, pet.worldH * .5), isDark() === mq.matches, document.body.dataset.bg || null]") as? [Any]
            XCTAssertEqual(r?[0] as? Int, 0)
            XCTAssertEqual(r?[1] as? Bool, true, "the desk pet's colors do not change")
            XCTAssertTrue(r?[2] is NSNull)
        }
    }

    /// The shop's pictures (`DecorArt`) draw the scene's own pixels and colors: the props' rows and colors, and
    /// each backdrop's sky and ground in either appearance (the page's CSS).
    func testTheShopPicturesUseTheScenesPixelsAndColors() async throws {
        try await scene(.popover) { scene in
            let text = try await js(scene, "JSON.stringify({PLANT, PLANT_C, LANTERN, LANTERN_C, LANTERN_OFF, TENT, TENT_C})") as? String
            let art = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
            func colors(_ swift: [Character: String]) -> [String: String] {
                Dictionary(uniqueKeysWithValues: swift.map { (String($0.key), $0.value) })
            }
            XCTAssertEqual(art["PLANT"] as? [String], DecorArt.plant)
            XCTAssertEqual(art["LANTERN"] as? [String], DecorArt.lantern)
            XCTAssertEqual(art["TENT"] as? [String], DecorArt.tent)
            XCTAssertEqual(art["PLANT_C"] as? [String: String], colors(DecorArt.plantColors))
            XCTAssertEqual(art["LANTERN_C"] as? [String: String], colors(DecorArt.lanternLit))
            XCTAssertEqual(art["LANTERN_OFF"] as? [String: String], colors(DecorArt.lanternOff))
            XCTAssertEqual(art["TENT_C"] as? [String: String], colors(DecorArt.tentColors))
        }
        let page = DigimonSceneHTML.page
        let rule = /data-bg=(\w+)\]\{--scene-top:(#\w+);--scene-bot:(#\w+);--ground:(#\w+)\}/
        var light: [String: [String]] = [:], dark: [String: [String]] = [:]
        let darkStart = try XCTUnwrap(page.range(of: "@media (prefers-color-scheme: dark){\nbody.popover")).lowerBound
        for m in page.matches(of: rule) {
            let colors = [String(m.output.2), String(m.output.3), String(m.output.4)], name = String(m.output.1)
            if m.range.lowerBound < darkStart { light[name] = colors } else { dark[name] = colors }
        }
        for item in DigimonDecor.all(.backdrop) {
            XCTAssertEqual(DecorArt.sky(item, dark: false), light[item.rawValue], "\(item) light")
            XCTAssertEqual(DecorArt.sky(item, dark: true), dark[item.rawValue] ?? light[item.rawValue], "\(item) dark")
        }
        let plain = /:root\{--scene-top:(#\w+);--scene-bot:(#\w+);--ground:(#\w+)\}/
        let roots = page.matches(of: plain).map { [String($0.output.1), String($0.output.2), String($0.output.3)] }
        XCTAssertEqual(roots.count, 2)
        XCTAssertEqual(DecorArt.sky(nil, dark: false), roots.first)
        XCTAssertEqual(DecorArt.sky(nil, dark: true), roots.last)
    }

    /// The desktop pet can leave its prop in storage while the popover scene keeps it.
    func testThePropCanStayInStorageOnTheDesktopOnly() async throws {
        for mode in [DigimonScene.Mode.popover, .desk] {
            try await scene(mode) { scene in
                let shown = try await js(scene, """
                (() => { quiet(); const x = pet.propX(), gy = pet.ground(), rect = [x - 8, gy - 40, 56, 41];
                  app.apply({prop: null}); pet.draw(); const without = painted(...rect);
                  app.apply({prop: 'tent', propOnDesk: false}); pet.draw(); const off = painted(...rect) - without;
                  app.apply({prop: 'tent', propOnDesk: true}); pet.draw(); const on = painted(...rect) - without;
                  app.apply({prop: null}); return [off, on]; })()
                """) as? [Int]
                XCTAssertGreaterThan(shown?[1] ?? 0, 20, "\(mode): shown with the switch on")
                if mode == .desk { XCTAssertEqual(shown?[0], 0, "the desktop pet's prop is put away") }
                else { XCTAssertGreaterThan(shown?[0] ?? 0, 20, "the popover keeps it") }
            }
        }
    }

    func testEachPropStandsOnTheGroundInBothScenes() async throws {
        for mode in [DigimonScene.Mode.popover, .desk] {
            try await scene(mode) { scene in
                for prop in DigimonDecor.all(.prop).map(\.rawValue) {
                    let shown = try await js(scene, """
                    (() => { quiet(); const x = pet.propX(), gy = pet.ground(), rect = [x - 8, gy - 40, 56, 41];
                      app.apply({prop: null}); pet.draw(); const without = painted(...rect);
                      app.apply({prop: '\(prop)'}); pet.draw(); return painted(...rect) - without; })()
                    """) as? Int
                    XCTAssertGreaterThan(shown ?? 0, 20, "\(mode) \(prop)")
                }
                _ = try await js(scene, "app.apply({prop: null}); true")
            }
        }
    }
}
