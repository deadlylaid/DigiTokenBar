import XCTest
@testable import PokeTokenBar

/// Step 34 (docs/digimon/step34-regulars.md): a visitor that comes again builds up hearts, and leaves a
/// keepsake on its third and fifth visit.
final class DigimonRegularsTests: XCTestCase {
    private let engine = EvolutionEngine()
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
    private func day(_ n: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: n, hour: 15))! }

    /// `species` comes by on day `n` (the day's book set by hand, the counts kept).
    private func arrive(_ species: String, day n: Int, _ state: inout DigimonState) {
        let now = day(n)
        var book = state.luck ?? LuckBook()
        book.day = engine.dayKey(now)
        book.visits = [DigimonVisit(species: species, tier: .common, at: now.addingTimeInterval(-3600))]
        state.luck = book
        engine.updateLuck(&state, at: now)
    }

    func testEachVisitCountsAndTheThirdAndFifthLeaveAKeepsake() throws {
        var state = DigimonState.newEgg(lineID: "agumon")
        var numbers: [Int] = [], left: [String?] = []
        for n in 1...6 {
            arrive("koromon", day: n, &state)
            let visit = try XCTUnwrap(state.luck?.visits.first)
            XCTAssertTrue(visit.arrived)
            numbers.append(visit.visitNumber)
            left.append(visit.keepsake)
        }
        XCTAssertEqual(numbers, [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(left.map { $0 != nil }, [false, false, true, false, true, false])
        let keepsakes = try XCTUnwrap(state.luck?.keepsakes)
        XCTAssertEqual(keepsakes.map(\.visit), [3, 5])
        XCTAssertEqual(keepsakes.map(\.from), ["koromon", "koromon"])
        XCTAssertEqual(keepsakes.map(\.kind), [DigimonKeepsake.Kind.of("koromon", visit: 3).rawValue,
                                               DigimonKeepsake.Kind.of("koromon", visit: 5).rawValue])
        XCTAssertEqual(keepsakes.first?.day, engine.dayKey(day(3)))
        XCTAssertEqual(state.luck?.friends["koromon"], 6)
    }

    func testAVisitorMetBeforeTheCountBeganHasComeOnceAlready() throws {
        var state = DigimonState.newEgg(lineID: "agumon")
        state.sightings = ["koromon"]
        arrive("koromon", day: 1, &state)
        XCTAssertEqual(state.luck?.visits.first?.visitNumber, 2)
        XCTAssertFalse(state.luck?.visits.first?.firstSeen ?? true)
        arrive("koromon", day: 2, &state)
        XCTAssertNotNil(state.luck?.visits.first?.keepsake, "so its third visit is the next one")
        // One only raised, never a visitor, starts at the first.
        var raised = DigimonState.newEgg(lineID: "agumon")
        raised.dex = ["koromon"]
        arrive("koromon", day: 1, &raised)
        XCTAssertEqual(raised.luck?.visits.first?.visitNumber, 1)
    }

    func testDifferentVisitorsCountApart() {
        var state = DigimonState.newEgg(lineID: "agumon")
        arrive("koromon", day: 1, &state)
        arrive("tunomon", day: 2, &state)
        arrive("koromon", day: 3, &state)
        XCTAssertEqual(state.luck?.friends, ["koromon": 2, "tunomon": 1])
        XCTAssertEqual(state.luck?.keepsakes, [])
    }

    func testTheKeepsakeIsTheSameEverywhereAndTheKindsAreVaried() {
        XCTAssertEqual(DigimonKeepsake.Kind.of("koromon", visit: 3), DigimonKeepsake.Kind.of("koromon", visit: 3))
        let kinds = Set(engine.catalog.sortedSpecies.prefix(120).flatMap { s in [3, 5].map { DigimonKeepsake.Kind.of(s.key, visit: $0) } })
        XCTAssertGreaterThanOrEqual(kinds.count, 10, "most kinds turn up")
        for kind in DigimonKeepsake.Kind.allCases {
            XCTAssertFalse(DigimonText(.ko).keepsakeName(kind).isEmpty)
            XCTAssertFalse(kind.symbol.isEmpty)
        }
    }

    func testAnOldSaveReadsWithNoRegularsAndANewerKindIsKept() throws {
        let book = try JSONDecoder().decode(LuckBook.self, from: Data(#"{"day":"2026-11-01","visits":[{"species":"koromon","tier":"common","at":0}]}"#.utf8))
        XCTAssertEqual(book.friends, [:])
        XCTAssertEqual(book.keepsakes, [])
        XCTAssertEqual(book.visits.first?.visitNumber, 0)
        XCTAssertNil(book.visits.first?.keepsake)
        let newer = try JSONDecoder().decode(DigimonKeepsake.self, from: Data(#"{"kind":"comet","from":"koromon","visit":3,"day":"2026-11-03"}"#.utf8))
        XCTAssertNil(newer.known)
        XCTAssertEqual(newer.kind, "comet", "kept as it is for the newer version")
        XCTAssertEqual(DigimonText(.ko).keepsakeName(newer.known), "작은 선물")
        // And a round trip keeps them.
        var saved = LuckBook()
        saved.friends = ["koromon": 3]
        saved.keepsakes = [newer]
        XCTAssertEqual(try JSONDecoder().decode(LuckBook.self, from: JSONEncoder().encode(saved)), saved)
    }

    func testTheGreetingFollowsHowOftenItCameAndTheKeepsakeWordItsName() {
        let t = DigimonText(.ko)
        XCTAssertEqual(t.visitorGreeting("코로몬", firstSeen: true, visit: 1), "처음 보는 디지몬이다!")
        XCTAssertEqual(t.visitorGreeting("코로몬", firstSeen: false, visit: 1), "코로몬 왔다!")
        XCTAssertEqual(t.visitorGreeting("코로몬", firstSeen: false, visit: 2), "코로몬 또 왔다!")
        XCTAssertEqual(t.visitorGreeting("코로몬", firstSeen: false, visit: 4), "코로몬 자주 오네!")
        XCTAssertEqual(t.visitorGreeting("코로몬", firstSeen: false, visit: 9), "단골 코로몬!")
        XCTAssertEqual(t.keepsakeCallout(.bell), "작은 종을 두고 갔어!")
        XCTAssertEqual(t.keepsakeCallout(.sparkles), "반짝이 가루를 두고 갔어!")
        XCTAssertEqual(t.keepsakeHelp("작은 종", from: "코로몬", visit: 3), "코로몬이 3번째 방문에 두고 간 작은 종")
        XCTAssertEqual(t.keepsakeHelp("작은 종", from: "피요몬", visit: 5), "피요몬이 5번째 방문에 두고 간 작은 종")
    }
}
