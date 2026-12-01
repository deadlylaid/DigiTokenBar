import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Line badges (docs/digimon/step26-line-badges.md): raising every member of a line, the friend-only ones too,
/// completes it. The evolution that raises the last one is followed by `.lineCompleted`; the dex shows each
/// line's count and its badge.
final class DigimonLineBadgeTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    /// The user picks among the candidates: `choose` raises exactly the Digimon a test names.
    private let engine: EvolutionEngine = {
        var growth = GrowthRules.standard
        growth.userPicksEvolution = true
        growth.cardConditions = false
        return EvolutionEngine(growth: growth)
    }()
    private var catalog: DigimonCatalog { engine.catalog }

    /// At `from` on `line`, offered `to`, with `dex` raised before.
    private func state(at from: String, line: String, offered to: String, dex: Set<String>) -> DigimonState {
        var s = DigimonState.newEgg(lineID: line)
        let species = catalog.species(from)!
        s.partner.speciesKey = from
        s.partner.level = species.level
        s.partner.path = [from]
        s.partner.stageExp = 120
        s.dex = dex
        s.pendingChoice = PendingChoice(candidates: [to], offeredAt: date)
        return s
    }

    private var agumon: DigimonLine { catalog.lines["agumon"]! }

    func testRaisingTheLastMemberCompletesTheLine() {
        var s = state(at: "agumon", line: "agumon", offered: "orgemon", dex: Set(agumon.members).subtracting(["orgemon"]))
        XCTAssertFalse(DigimonDex.lineProgress(agumon, dex: s.dex).complete)
        let events = engine.choose(&s, "orgemon", at: date)
        XCTAssertEqual(events, [.evolved(from: "agumon", to: "orgemon"), .lineCompleted(lineID: "agumon")])
        let progress = DigimonDex.lineProgress(agumon, dex: s.dex)
        XCTAssertTrue(progress.complete)
        XCTAssertEqual(progress.raised, Set(agumon.members).count)
    }

    func testOneRaisedBeforeOrOneStillMissingDoesNotComplete() {
        // Already complete: raising Orgemon again is not a new completion (a line complete before an update).
        var again = state(at: "agumon", line: "agumon", offered: "orgemon", dex: Set(agumon.members))
        XCTAssertEqual(engine.choose(&again, "orgemon", at: date), [.evolved(from: "agumon", to: "orgemon")])
        // Omegamon (a friend's Jogress) still missing: not complete.
        var missing = state(at: "agumon", line: "agumon", offered: "orgemon",
                            dex: Set(agumon.members).subtracting(["orgemon", "omegamon"]))
        XCTAssertEqual(engine.choose(&missing, "orgemon", at: date), [.evolved(from: "agumon", to: "orgemon")])
        XCTAssertEqual(DigimonDex.lineProgress(agumon, dex: missing.dex).raised, Set(agumon.members).count - 1)
    }

    func testADigimonSharedByTwoLinesCompletesBoth() throws {
        // Any Digimon in two lines that one of them grows into.
        let lines = catalog.lines.values.sorted { $0.id < $1.id }
        var found: (from: String, to: String, line: DigimonLine, other: DigimonLine)?
        search: for line in lines {
            for from in line.members {
                for evo in catalog.nextEvolutions(from: from, in: line) {
                    if let other = lines.first(where: { $0.id != line.id && $0.members.contains(evo.to) }) {
                        found = (from, evo.to, line, other); break search
                    }
                }
            }
        }
        let f = try XCTUnwrap(found)
        let dex = Set(f.line.members).union(f.other.members).subtracting([f.to])
        var s = state(at: f.from, line: f.line.id, offered: f.to, dex: dex)
        let events = engine.choose(&s, f.to, at: date)
        let expected = [f.line.id, f.other.id].sorted().map { DigimonEvent.lineCompleted(lineID: $0) }
        XCTAssertEqual(events, [.evolved(from: f.from, to: f.to)] + expected)
    }

    func testTheDexMenuShowsTheBadgeButNotTheCount() {
        let t = DigimonText(.ko)
        let total = Set(agumon.members).count
        let part = DigimonDex.lineProgress(agumon, dex: ["botamon", "koromon", "agumon"])
        XCTAssertEqual(t.lineMenuName(agumon, catalog: catalog, graduated: 0, progress: part), "아구몬")
        let full = DigimonDex.lineProgress(agumon, dex: Set(agumon.members))
        XCTAssertEqual(t.lineMenuName(agumon, catalog: catalog, graduated: 2, progress: full), "🏅 아구몬 · 졸업 2번")
        XCTAssertEqual(full.raised, total)
        XCTAssertEqual(DigimonText(.en).lineCompletedSay("Agumon"), "Agumon line complete!")
    }

    @MainActor
    func testTheSceneCheersForACompletedLine() async throws {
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
        (() => { pet.loves = []; pet.callout = null; app.cmd({type: 'lineDone', text: '아구몬 줄기 완성!'});
          return JSON.stringify({hearts: pet.loves.length, said: pet.callout && pet.callout.text}); })()
        """) as? String
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
        XCTAssertGreaterThan(r["hearts"] as? Int ?? 0, 0)
        XCTAssertEqual(r["said"] as? String, "아구몬 줄기 완성!")
    }
}
