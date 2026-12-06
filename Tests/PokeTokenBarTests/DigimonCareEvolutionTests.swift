import XCTest
@testable import PokeTokenBar

/// Care leans the chance evolution toward the canon route a little (docs/digimon/step31-next-round.md):
/// treats and balls, and the day's first stroke, count this stage; up to six of them.
@MainActor
final class DigimonCareEvolutionTests: XCTestCase {
    private let engine = EvolutionEngine()
    private let day0 = Date(timeIntervalSince1970: 1_796_180_400)

    private func agumon(care: Int = 0) -> DigimonState {
        var s = DigimonState.newEgg(lineID: "agumon")
        s.partner.speciesKey = "agumon"; s.partner.level = .child; s.partner.path = ["agumon"]
        s.partner.stageSignals.care = care
        s.playerID = "player0001"
        return s
    }

    /// Agumon's canon route (Greymon) and one that is not.
    private func routes() throws -> (canon: String, other: String) {
        let line = try XCTUnwrap(engine.catalog.lines["agumon"])
        let next = engine.catalog.nextEvolutions(from: "agumon", in: line)
        let canon = try XCTUnwrap(next.first(where: \.canon)?.to)
        let other = try XCTUnwrap(next.first(where: { !$0.canon })?.to)
        return (canon, other)
    }

    func testCareLeansTowardTheCanonRouteUpToSix() throws {
        let (canon, other) = try routes()
        let none = engine.drawWeight(canon, for: agumon())
        XCTAssertEqual(engine.drawWeight(canon, for: agumon(care: 2)) - none, 2 * EvolutionEngine.careCanonBonus, accuracy: 1e-9)
        XCTAssertEqual(engine.drawWeight(canon, for: agumon(care: 6)) - none, 0.3, accuracy: 1e-9)
        XCTAssertEqual(engine.drawWeight(canon, for: agumon(care: 40)), engine.drawWeight(canon, for: agumon(care: 6)), "capped")
        XCTAssertEqual(engine.drawWeight(other, for: agumon(care: 6)), engine.drawWeight(other, for: agumon()), "other routes as they were")
    }

    func testTreatsBallsAndTheDaysFirstStrokeCount() {
        var s = agumon()
        for _ in 0..<3 { _ = engine.touchSurprise(&s, .care, at: day0) }
        XCTAssertEqual(s.partner.stageSignals.care, 3)
        for _ in 0..<10 { _ = engine.touchSurprise(&s, .pat, at: day0) }
        XCTAssertEqual(s.partner.stageSignals.care, 4, "only the first stroke of the day")
        _ = engine.touchSurprise(&s, .pat, at: day0.addingTimeInterval(86_400))
        XCTAssertEqual(s.partner.stageSignals.care, 5, "and the next day's first")
    }

    func testAnOldSaveHasNoCareAndTheSceneHearsWhenItWasCaredFor() throws {
        let old = #"{"tokens":10,"battles":2,"battleWins":1}"#
        XCTAssertEqual(try JSONDecoder().decode(GrowthSignals.self, from: Data(old.utf8)).care, 0)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("care-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (care, cared) in [(2, false), (3, true)] {
            let url = dir.appendingPathComponent("s\(care).json")
            try JSONEncoder().encode(DigimonStore.Saved(digimon: agumon(care: care))).write(to: url)
            let hub = DigimonSceneHub(digimon: DigimonStore(fileURL: url, clock: { Date() }))
            XCTAssertEqual(hub.sceneState()["cared"] as? Bool, cared)
        }
    }
}
