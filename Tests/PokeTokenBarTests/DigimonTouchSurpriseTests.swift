import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Surprise from the user's touch (docs/digimon/step28-touch-surprise.md): a stroke surprises it one time in
/// ten and the first surprise of a day gives a point; a treat or a ball three in ten, three points a day
/// together. The same touches give the same surprises.
final class DigimonTouchSurpriseTests: XCTestCase {
    private var engine: EvolutionEngine {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return EvolutionEngine(calendar: calendar)
    }
    /// 2026-12-02 12:00 in Seoul.
    private let day0 = Date(timeIntervalSince1970: 1_796_180_400)

    private func hatched(_ player: String = "player0001") -> DigimonState {
        var s = DigimonState.newEgg(lineID: "agumon")
        s.partner.speciesKey = "agumon"; s.partner.level = .child; s.partner.path = ["agumon"]
        s.playerID = player
        return s
    }

    func testAStrokeSurprisesAboutOneTimeInTenAndATreatThreeInTen() {
        let engine = engine
        var pats = 0, cares = 0, n = 0
        for d in 0..<200 {
            var s = hatched("p\(d)")
            for _ in 0..<10 {
                n += 1
                if engine.touchSurprise(&s, .pat, at: day0).surprised { pats += 1 }
                if engine.touchSurprise(&s, .care, at: day0).surprised { cares += 1 }
            }
        }
        XCTAssertEqual(Double(pats) / Double(n), 0.10, accuracy: 0.03, "\(pats) of \(n)")
        XCTAssertEqual(Double(cares) / Double(n), 0.30, accuracy: 0.04, "\(cares) of \(n)")
    }

    func testAStrokeGivesOnePointADayAndKeepsSurprisingAfter() {
        let engine = engine
        var s = hatched()
        s.luck = LuckBook()
        var results: [TouchResult] = []
        for _ in 0..<200 { results.append(engine.touchSurprise(&s, .pat, at: day0)) }
        let surprised = results.filter(\.surprised)
        XCTAssertGreaterThan(surprised.count, 3)
        XCTAssertEqual(results.map(\.points).reduce(0, +), 1, "one point a day for strokes")
        XCTAssertEqual(surprised.first?.points, 1, "the first surprise of the day gives it")
        XCTAssertTrue(surprised.dropFirst().allSatisfy { $0.points == 0 }, "later ones still surprise, without a point")
        XCTAssertEqual(s.luck?.surprise, 1)
        // The next day gives one again.
        var next = 0
        for _ in 0..<200 { next += engine.touchSurprise(&s, .pat, at: day0.addingTimeInterval(86_400)).points }
        XCTAssertEqual(next, 1)
        XCTAssertEqual(s.luck?.surprise, 2)
    }

    func testTreatsAndBallsGiveThreePointsADayTogether() {
        let engine = engine
        var s = hatched()
        var points = 0
        for _ in 0..<100 { points += engine.touchSurprise(&s, .care, at: day0).points }
        XCTAssertEqual(points, 3)
        XCTAssertEqual(s.luck?.carePoints, 3)
        // Strokes keep their own point.
        var pat = 0
        for _ in 0..<100 { pat += engine.touchSurprise(&s, .pat, at: day0).points }
        XCTAssertEqual(pat, 1)
        XCTAssertEqual(s.luck?.surprise, 4)
    }

    func testTheSameTouchesGiveTheSameSurprises() {
        let engine = engine
        var a = hatched(), b = hatched()
        let first = (0..<30).map { _ in engine.touchSurprise(&a, .care, at: day0).surprised }
        let again = (0..<30).map { _ in engine.touchSurprise(&b, .care, at: day0).surprised }
        XCTAssertEqual(first, again, "a restart or a restored backup touches the same way")
    }

    func testAnEggIsNotSurprised() {
        let engine = engine
        var s = DigimonState.newEgg(lineID: "agumon")
        for _ in 0..<100 { XCTAssertEqual(engine.touchSurprise(&s, .pat, at: day0), TouchResult()) }
        XCTAssertNil(s.luck)
    }

    func testAnOldLuckBookReadsWithNoTouches() throws {
        let old = #"{"day":"2026-11-30","fortune":"clear","visits":[],"stamps":2,"stampDay":"2026-11-30","cardsCompleted":0,"surprise":7}"#
        let book = try JSONDecoder().decode(LuckBook.self, from: Data(old.utf8))
        XCTAssertEqual(book.surprise, 7)
        XCTAssertEqual(book.pats, 0)
        XCTAssertEqual(book.touchDay, "")
        let round = try JSONDecoder().decode(LuckBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(round, book)
    }

    /// Only a treat or a ball given counts: past the hand-care limit it says it is full, and that is no touch.
    @MainActor
    func testATreatRefusedForTheLimitIsNotCounted() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("touch-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("s.json")
        try JSONEncoder().encode(DigimonStore.Saved(digimon: hatched())).write(to: url)
        let hub = DigimonSceneHub(digimon: DigimonStore(fileURL: url, clock: { self.day0 }))
        for i in 0..<5 { hub.handFeed(now: day0.addingTimeInterval(Double(i))) }
        XCTAssertEqual(hub.digimon.state.luck?.cares, DigimonSceneHub.CareLimit.max, "the two refused are not touches")
        for i in 0..<2 { hub.throwBall(now: day0.addingTimeInterval(Double(i))) }
        XCTAssertEqual(hub.digimon.state.luck?.cares, DigimonSceneHub.CareLimit.max + 2, "balls count with treats")
    }

    @MainActor
    func testTheSceneStartlesForASurprise() async throws {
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
        scene.apply(["key": "agumon", "line": "agumon", "stage": 3, "sleeping": false, "lang": "ko"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet")) as? Bool ?? false
        }
        XCTAssertTrue(ready)
        let text = try await scene.webView.evaluateJavaScript("""
        (() => {
          pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999}); pet.loves = []; pet.callout = null;
          app.cmd({type: 'surprised', text: '앗! 놀람 +1'});
          const stroke = {excl: pet.excl, said: pet.callout && pet.callout.text, hearts: pet.loves.length};
          // A treat that ends in a surprise: no hearts, the word and the "!".
          pet.enter('idle', {dur: 99999}); pet.callout = null; pet.excl = 0;
          app.cmd({type: 'treat', full: false, text: '냠냠!', surprise: '앗!'});
          let excl = 0, said = null;
          for (let i = 0; i < 160; i++) { pet.update(30); excl = Math.max(excl, pet.excl); if (pet.callout) said = pet.callout.text; }
          const treat = {excl, said, hearts: pet.loves.length};
          // A ball that ends in a surprise.
          pet.enter('idle', {dur: 99999}); pet.callout = null; pet.loves = [];
          app.cmd({type: 'toss', tired: false, text: '또 던져 줘!', surprise: '앗! 놀람 +1'});
          let bx = 0, bsaid = null;
          for (let i = 0; i < 700; i++) { pet.update(30); bx = Math.max(bx, pet.excl); if (pet.callout) bsaid = pet.callout.text; }
          return JSON.stringify({stroke, treat, ball: {excl: bx, said: bsaid, hearts: pet.loves.length, over: !pet.act}});
        })()
        """) as? String
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: [String: Any]])
        XCTAssertGreaterThan(r["stroke"]?["excl"] as? Double ?? 0, 0)
        XCTAssertEqual(r["stroke"]?["said"] as? String, "앗! 놀람 +1")
        XCTAssertEqual(r["stroke"]?["hearts"] as? Int, 0, "a surprise instead of the hearts")
        XCTAssertGreaterThan(r["treat"]?["excl"] as? Double ?? 0, 0)
        XCTAssertEqual(r["treat"]?["said"] as? String, "앗!")
        XCTAssertGreaterThan(r["ball"]?["excl"] as? Double ?? 0, 0)
        XCTAssertEqual(r["ball"]?["said"] as? String, "앗! 놀람 +1")
        XCTAssertEqual(r["ball"]?["hearts"] as? Int, 0)
        XCTAssertEqual(r["ball"]?["over"] as? Bool, true)
    }
}
