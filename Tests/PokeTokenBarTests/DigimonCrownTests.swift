import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Step 37 (docs/digimon/step37-crowns-more-moves.md): now and then a visitor is huge or tiny, drawn so in the
/// scene, with a gold or silver crown on its dex card.
@MainActor
final class DigimonCrownTests: XCTestCase {
    private let engine = EvolutionEngine()
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
    private func day(_ n: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 15))!.addingTimeInterval(Double(n) * 86_400) }

    private func arrive(_ species: String, day n: Int, _ state: inout DigimonState) {
        let now = day(n)
        var book = state.luck ?? LuckBook()
        book.day = engine.dayKey(now)
        book.visits = [DigimonVisit(species: species, tier: .common, at: now.addingTimeInterval(-3600))]
        state.luck = book
        engine.updateLuck(&state, at: now)
    }

    func testAboutOneVisitorInTwelveIsHugeOrTiny() {
        var state = DigimonState.newEgg(lineID: "agumon")
        state.playerID = "crown-test"
        var giant = 0, tiny = 0, n = 0
        for d in 0..<200 { for s in engine.catalog.sortedSpecies.prefix(20) {
            n += 1
            switch engine.visitorSize(state, species: s.key, day: engine.dayKey(day(d))) {
            case .giant: giant += 1
            case .tiny: tiny += 1
            case nil: break
            }
        } }
        XCTAssertEqual(Double(giant) / Double(n), 0.04, accuracy: 0.015)
        XCTAssertEqual(Double(tiny) / Double(n), 0.04, accuracy: 0.015)
        XCTAssertEqual(engine.visitorSize(state, species: "koromon", day: "2026-11-05"),
                       engine.visitorSize(state, species: "koromon", day: "2026-11-05"), "the same everywhere")
    }

    func testACrownedArrivalIsRecordedOncePerSize() throws {
        var state = DigimonState.newEgg(lineID: "agumon")
        state.playerID = "crown-test"
        let days = (0..<400).filter { engine.visitorSize(state, species: "koromon", day: engine.dayKey(day($0))) == .giant }
        let plain = try XCTUnwrap((0..<400).first { engine.visitorSize(state, species: "koromon", day: engine.dayKey(day($0))) == nil })
        XCTAssertGreaterThanOrEqual(days.count, 2)
        arrive("koromon", day: plain, &state)
        XCTAssertNil(state.luck?.visits.first?.size)
        XCTAssertNil(state.luck?.crowns["koromon"])
        arrive("koromon", day: days[0], &state)
        XCTAssertEqual(state.luck?.visits.first?.size, .giant)
        arrive("koromon", day: days[1], &state)
        XCTAssertEqual(state.luck?.crowns["koromon"], ["giant"], "a crown is kept once")
    }

    func testAnOldSaveReadsWithNoCrownsAndANewerSizeAsNone() throws {
        let book = try JSONDecoder().decode(LuckBook.self, from: Data(#"{"day":"2026-11-01","visits":[{"species":"koromon","tier":"common","at":0,"size":"colossal"}]}"#.utf8))
        XCTAssertEqual(book.crowns, [:])
        XCTAssertNil(book.visits.first?.size)
        var saved = LuckBook()
        saved.crowns = ["koromon": ["giant", "tiny"]]
        XCTAssertEqual(try JSONDecoder().decode(LuckBook.self, from: JSONEncoder().encode(saved)), saved)
    }

    func testTheGreetingSaysHowBigItIs() {
        let t = DigimonText(.ko)
        XCTAssertEqual(t.crownedGreeting("코로몬", .giant), "엄청 큰 코로몬이다!")
        XCTAssertEqual(t.crownedGreeting("코로몬", .tiny), "조그만 코로몬이다!")
        XCTAssertEqual(t.crownedGreeting("피요", .giant), "엄청 큰 피요다!", "no final consonant: 다")
        XCTAssertEqual(VisitorSize.giant.scale, 1.5)
        XCTAssertEqual(VisitorSize.tiny.scale, 0.6)
    }

    func testTheSceneDrawsAHugeVisitorBiggerAndATinyOneSmallerWithACrown() async throws {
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
        scene.sprite(key: "guest", dataURI: "data:image/png;base64," + png.base64EncodedString())
        scene.apply(["key": "agumon", "line": "agumon", "stage": 3, "sleeping": false, "lang": "ko", "still": true])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet && !!assets.guest")) as? Bool ?? false
        }
        XCTAssertTrue(ready)
        let text = try await scene.webView.evaluateJavaScript("""
        JSON.stringify((() => {
          const measure = (scale, size) => {
            pet.guest = null; pet.guests = []; pet.bug = null; pet.bugIn = 1e9; pet.callout = null; pet.enter('idle', {dur: 99999});
            pet.visit({visitor: 'guest', tier: 'common', greet: 'hi', scale, size});
            pet.updateGuest(16);
            const G = pet.guest; G.x = pet.worldW * .7; G.alpha = 1;
            const before = pet.guest; pet.guest = null; pet.draw();
            const base = pet.ctx.getImageData(0, 0, pet.cv.width, pet.cv.height).data;
            pet.guest = before; pet.draw();
            const d = pet.ctx.getImageData(0, 0, pet.cv.width, pet.cv.height).data;
            let n = 0, gold = 0;
            for (let i = 0; i < d.length; i += 4) {
              if (d[i] !== base[i] || d[i + 1] !== base[i + 1] || d[i + 2] !== base[i + 2]) n++;
              if (d[i] === 0xff && d[i + 1] === 0xd8 && d[i + 2] === 0x4a) gold++;
            }
            return {n, gold, sc: G.sc, crown: G.crown};
          };
          return {plain: measure(1, null), giant: measure(1.5, 'giant'), tiny: measure(0.6, 'tiny')};
        })())
        """) as? String
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: [String: Any]])
        let plain = try XCTUnwrap(r["plain"]?["n"] as? Int), giant = try XCTUnwrap(r["giant"]?["n"] as? Int)
        let tiny = try XCTUnwrap(r["tiny"]?["n"] as? Int)
        XCTAssertGreaterThan(Double(giant), Double(plain) * 1.6, "huge")
        XCTAssertLessThan(Double(tiny), Double(plain) * 0.7, "tiny")
        XCTAssertGreaterThan(r["giant"]?["gold"] as? Int ?? 0, 0, "a gold crown over the huge one")
        XCTAssertEqual(r["plain"]?["gold"] as? Int ?? -1, 0)
        XCTAssertEqual(r["tiny"]?["crown"] as? String, "tiny")
    }
}
