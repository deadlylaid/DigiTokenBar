import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Step 33 (docs/digimon/step33-away-winter-garden.md): the story of while you were away, the winter
/// festival and the ground that grows with the dex.
@MainActor
final class DigimonAwayWinterTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
    private func day(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Per-test defaults, so the time-away log of one test never reaches another.
    private lazy var defaults: UserDefaults = {
        let suite = "away-\(UUID())"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }()
    private var saveURL: URL?

    private func hub(_ edit: (inout DigimonState) -> Void = { _ in }) throws -> DigimonSceneHub {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("away-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var s = DigimonState.newEgg(lineID: "agumon")
        edit(&s)
        let url = dir.appendingPathComponent("s.json")
        try JSONEncoder().encode(DigimonStore.Saved(digimon: s)).write(to: url)
        saveURL = url
        return DigimonSceneHub(digimon: DigimonStore(fileURL: url, clock: { Date() }), defaults: defaults)
    }

    /// The app started again on the same save and the same Mac.
    private func restarted() throws -> DigimonSceneHub {
        DigimonSceneHub(digimon: DigimonStore(fileURL: try XCTUnwrap(saveURL), clock: { Date() }), defaults: defaults)
    }

    // MARK: The winter festival

    func testTheFestivalIsDecemberAndNewYearsDay() {
        XCTAssertFalse(DigimonSeason.isWinterFestival(day(11, 30), calendar: calendar))
        XCTAssertTrue(DigimonSeason.isWinterFestival(day(12, 1, 0), calendar: calendar))
        XCTAssertTrue(DigimonSeason.isWinterFestival(day(12, 31, 23), calendar: calendar))
        XCTAssertTrue(DigimonSeason.isWinterFestival(day(1, 1, year: 2027), calendar: calendar))
        XCTAssertFalse(DigimonSeason.isWinterFestival(day(1, 2, year: 2027), calendar: calendar))
    }

    func testTheHolidaysAndTheDaysAVisitorComes() {
        XCTAssertNil(DigimonSeason.holiday(day(12, 23), calendar: calendar))
        XCTAssertEqual(DigimonSeason.holiday(day(12, 24), calendar: calendar), .christmas)
        XCTAssertEqual(DigimonSeason.holiday(day(12, 25), calendar: calendar), .christmas)
        XCTAssertNil(DigimonSeason.holiday(day(12, 26), calendar: calendar))
        XCTAssertEqual(DigimonSeason.holiday(day(1, 1, year: 2027), calendar: calendar), .newYear)
        XCTAssertFalse(DigimonSeason.bringsVisitor(day(12, 24), calendar: calendar), "the Eve has the hat, not the visitor")
        XCTAssertTrue(DigimonSeason.bringsVisitor(day(12, 25), calendar: calendar))
        XCTAssertTrue(DigimonSeason.bringsVisitor(day(1, 1, year: 2027), calendar: calendar))
    }

    func testChristmasDayBringsAVisitorNeverSeenAndAnOrdinaryDayDoesNot() {
        let engine = EvolutionEngine()
        var christmas = DigimonState.newEgg(lineID: "agumon")
        christmas.dex = ["agumon", "koromon", "botamon"]
        engine.updateLuck(&christmas, at: day(12, 25, 15))
        let special = christmas.luck?.visits.filter(\.special) ?? []
        XCTAssertEqual(special.count, 1)
        if let guest = special.first {
            XCTAssertFalse(christmas.dex.contains(guest.species), "never raised before")
            XCTAssertTrue([VisitorTier.veryRare, .legendary].contains(guest.tier))
            XCTAssertTrue(guest.arrived, "it came in the morning, so it is here by the afternoon")
        }
        var ordinary = DigimonState.newEgg(lineID: "agumon")
        ordinary.dex = ["agumon", "koromon", "botamon"]
        engine.updateLuck(&ordinary, at: day(12, 20, 15))
        XCTAssertFalse(ordinary.luck?.visits.contains(where: \.special) ?? true)
    }

    func testTheSceneHearsTheFestivalUnlessItIsTurnedOff() throws {
        let h = try hub()
        h.clock = { self.day(12, 25) }
        XCTAssertEqual(h.sceneState()["winter"] as? Bool, true)
        XCTAssertEqual(h.sceneState()["holiday"] as? String, "christmas")
        let suite = "away-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        h.setSeasonal(false, defaults: defaults)
        XCTAssertEqual(defaults.object(forKey: DigimonSeason.decorationsKey) as? Bool, false)
        XCTAssertEqual(h.sceneState()["winter"] as? Bool, false)
        XCTAssertTrue(h.sceneState()["holiday"] is NSNull)
        h.setSeasonal(true, defaults: defaults)
        h.clock = { self.day(11, 20) }
        XCTAssertEqual(h.sceneState()["winter"] as? Bool, false)
        XCTAssertTrue(h.sceneState()["holiday"] is NSNull)
    }

    // MARK: The ground

    func testTheGroundGrowsWithTheDexAndEachCompletedLinePlantsAFlower() throws {
        XCTAssertEqual(DigimonGarden.level(raised: 0), 0)
        XCTAssertEqual(DigimonGarden.level(raised: 9), 0)
        XCTAssertEqual(DigimonGarden.level(raised: 10), 1)
        XCTAssertEqual(DigimonGarden.level(raised: 49), 2)
        XCTAssertEqual(DigimonGarden.level(raised: 50), 3)
        XCTAssertEqual(DigimonGarden.level(raised: 500), DigimonGarden.thresholds.count)
        let engine = EvolutionEngine(), lines = engine.catalog.lines.values.sorted { $0.id < $1.id }
        let agumon = try XCTUnwrap(engine.catalog.lines["agumon"])
        XCTAssertEqual(DigimonGarden.flowers(lines: lines, dex: Set(agumon.members.dropLast())), [])
        XCTAssertEqual(DigimonGarden.flowers(lines: lines, dex: Set(agumon.members)), [agumon.eggColorHex])
        let h = try hub { $0.dex = Set(agumon.members) }
        XCTAssertEqual(h.sceneState()["garden"] as? Int, DigimonGarden.level(raised: agumon.members.count))
        XCTAssertEqual(h.sceneState()["flowers"] as? [String], [agumon.eggColorHex])
    }

    // MARK: While you were away

    func testShortAbsencesSayNothingAndALongOneAlwaysSaysSomething() {
        let t = DigimonText(.ko), start = day(12, 9, 9)
        let log = DigimonAwayLog(since: start)
        XCTAssertNil(log.story(now: start.addingTimeInterval(3599), holiday: nil, text: t) { $0 })
        XCTAssertEqual(log.story(now: start.addingTimeInterval(3600), holiday: nil, text: t) { $0 }, [t.awayMissedYou])
        XCTAssertEqual(log.story(now: start.addingTimeInterval(7200), holiday: .newYear, text: t) { $0 }, ["새해 복 많이 받아!"])
    }

    func testTheStoryTellsTheBiggestThingsFirstAndAtMostThree() {
        let t = DigimonText(.ko), start = day(12, 9, 9)
        var log = DigimonAwayLog(since: start)
        log.record([.visited(species: "koromon", tier: .common, firstSeen: false), .evolved(from: "agumon", to: "greymon"),
                    .fragmentFound(.courage, from: .goldenBug)])
        log.bugs = 3
        let names = ["koromon": "코로몬", "greymon": "그레이몬"]
        let story = log.story(now: start.addingTimeInterval(7200), holiday: nil, text: t) { names[$0] ?? $0 }
        XCTAssertEqual(story, ["왔구나! 기다렸어!", "그레이몬으로 진화했어!", "코로몬이 놀러 왔었어.", "버그를 3마리 잡았어!"])
        // A graduation is the news, and the evolutions before it are part of it.
        log.record([.graduated(lineID: "agumon", path: ["agumon", "greymon"])])
        let after = log.story(now: start.addingTimeInterval(7200), holiday: .christmas, text: t) { names[$0] ?? $0 }
        XCTAssertEqual(after?.first, "메리 크리스마스!")
        XCTAssertEqual(after?.dropFirst().first, "그레이몬 졸업식을 했어!")
        XCTAssertFalse(after?.contains("그레이몬으로 진화했어!") ?? true)
    }

    func testKoreanParticlesFollowTheLastSound() {
        let t = DigimonText(.ko)
        XCTAssertEqual(t.awayEvolved("그레이몬"), "그레이몬으로 진화했어!")
        XCTAssertEqual(t.awayEvolved("파닥몬"), "파닥몬으로 진화했어!")
        XCTAssertEqual(t.awayEvolved("엔젤"), "엔젤로 진화했어!", "ㄹ takes 로")
        XCTAssertEqual(t.awayEvolved("니드리"), "니드리로 진화했어!")
        XCTAssertEqual(t.awayVisitors(["코로몬"]), "코로몬이 놀러 왔었어.")
        XCTAssertEqual(t.awayVisitors(["피요"]), "피요가 놀러 왔었어.")
        XCTAssertEqual(t.awayVisitors(["코로몬", "피요"]), "코로몬이랑 피요가 놀러 왔었어.")
        XCTAssertEqual(t.awayVisitors(["피요", "코로몬"]), "피요랑 코로몬이 놀러 왔었어.")
        XCTAssertEqual(t.awayVisitors(["a", "b", "c"]), "손님이 3마리나 왔었어!")
        XCTAssertEqual(DigimonText(.en).awayBugs(1), "I caught a bug!")
    }

    func testTheHubCountsWhileThePopoverIsClosedAndAnOpeningPopoverTakesTheLog() async throws {
        let h = try hub()
        var now = day(12, 9, 9)
        h.clock = { now }
        h.popoverClosed()
        h.play([.visited(species: "koromon", tier: .common, firstSeen: false)], fed: false)
        XCTAssertEqual(h.away?.visitors, ["koromon"])
        XCTAssertNil(h.awayStory(h.away), "not an hour yet")
        now = now.addingTimeInterval(2 * 3600)
        let lines = try XCTUnwrap(h.awayStory(h.away))
        XCTAssertTrue(lines.contains { $0.contains(DigimonText(.ko).name(h.digimon.engine.catalog.species("koromon"))) })
        // The desktop pet does not take it; the popover does, and counting stops while it is open.
        let desk = DigimonScene(mode: .desk)
        h.register(desk)
        XCTAssertNotNil(h.away)
        let popover = DigimonScene(mode: .popover)
        h.register(popover)
        XCTAssertNil(h.away)
        h.play([.visited(species: "botamon", tier: .common, firstSeen: false)], fed: false)
        XCTAssertNil(h.away)
        h.popoverClosed()
        XCTAssertEqual(h.away?.since, now)
        XCTAssertEqual(h.away?.visitors, [])
    }

    func testTheLogSurvivesARestartAndTheTimeOffCountsAsAway() throws {
        let h = try hub()
        let start = day(12, 9, 9)
        h.clock = { start }
        h.popoverClosed()
        h.play([.evolved(from: "agumon", to: "greymon"), .visited(species: "koromon", tier: .common, firstSeen: false)], fed: false)
        let again = try restarted()   // an update: the app quits and opens again
        XCTAssertEqual(again.away?.since, start, "counted from when the popover closed, not from the restart")
        XCTAssertEqual(again.away?.evolvedTo, "greymon")
        XCTAssertEqual(again.away?.visitors, ["koromon"])
        again.clock = { start.addingTimeInterval(2 * 3600) }
        XCTAssertTrue(try XCTUnwrap(again.awayStory(again.away)).contains("그레이몬으로 진화했어!"))
        // Quit while the popover was open: nothing kept, the next run counts from its start.
        again.register(DigimonScene(mode: .popover))
        XCTAssertNil(defaults.data(forKey: DigimonAwayLog.defaultsKey))
        let fresh = try restarted()
        XCTAssertEqual(fresh.away?.visitors, [])
        XCTAssertNil(fresh.away?.evolvedTo)
    }

    // MARK: The scene

    func testTheSceneSaysEachLineInTurnAndDrawsTheFestivalWithoutErrors() async throws {
        let scene = DigimonScene(mode: .popover)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 360, height: 168), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 360, height: 168)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        scene.sprite(key: "agumon", dataURI: "data:image/png;base64," + png.base64EncodedString())
        scene.apply(["key": "agumon", "line": "agumon", "stage": 3, "sleeping": false, "lang": "ko", "still": true,
                     "winter": true, "holiday": "christmas", "garden": 5, "flowers": ["F28C3E", "3E8CF2"]])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet")) as? Bool ?? false
        }
        XCTAssertTrue(ready)
        let said = try await scene.webView.evaluateJavaScript("""
        (() => { pet.bug = null; pet.bugIn = 1e9; pet.callout = null; pet.enter('idle', {dur: 99999});
          app.cmd({type: 'tell', lines: ['하나', '둘', '셋']});
          const seen = [];
          for (let k = 0; k < 400; k++) {
            pet.update(30); pet.draw();
            const text = pet.callout && pet.callout.text;
            if (text && seen[seen.length - 1] !== text) seen.push(text);
          }
          return JSON.stringify({seen, hearts: pet.loves.length >= 0, head: typeof assets['agumon'].head.y});
        })()
        """) as? String
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(said).utf8)) as? [String: Any])
        XCTAssertEqual(result["seen"] as? [String], ["하나", "둘", "셋"])
        XCTAssertEqual(result["head"] as? String, "number")
    }
}
