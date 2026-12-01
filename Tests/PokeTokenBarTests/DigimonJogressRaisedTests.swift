import CryptoKit
import XCTest
@testable import PokeTokenBar

/// A friend's code lists every Digimon the friend has raised (docs/digimon/step27-jogress-raised.md), so a
/// Jogress no longer needs the friend to be raising a fitting partner at the very moment the stage is full.
final class DigimonJogressRaisedTests: XCTestCase {
    private var engine: EvolutionEngine {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return EvolutionEngine(calendar: calendar)
    }
    private var catalog: DigimonCatalog { engine.catalog }
    private let t0 = Date(timeIntervalSince1970: 1_794_625_200)

    private func code(_ species: String, raised: [String]?, nonce: UInt64 = 7) -> String {
        BattleCode.encode(BattleFighter(player: "friend02", species: species, level: catalog.species(species)!.level,
                                        training: 50, stage: 0, day: "2026-11-14", nonce: nonce, issuedAt: t0, raised: raised))
    }

    /// War Greymon full, Metal Garurumon raised before: waiting for a friend's code for Omegamon.
    private func waitingWarGreymon() -> DigimonState {
        var s = DigimonState.newEgg(lineID: "agumon")
        s.partner.speciesKey = "wargreymon"
        s.partner.level = .ultimate
        s.partner.path = ["botamon", "koromon", "agumon", "greymon", "metalgreymon", "wargreymon"]
        s.partner.stageStartedAt = t0.addingTimeInterval(-3 * 24 * 3600)
        s.partner.stageExp = engine.growth.threshold(for: .ultimate) - 1
        s.dex = Set(s.partner.path).union(["metalgarurumon"])
        engine.addUsage(&s, tokens: 200_000, provider: "claude_code", at: t0)
        XCTAssertTrue(engine.isJogressOpen(s))
        return s
    }

    func testTheRaisedListGoesThroughTheCode() throws {
        let raised = ["agumon", "gabumon", "metalgarurumon", "omegamon", "botamon"]
        let back = try BattleCode.decode(code("koromon", raised: raised), catalog: catalog, now: t0)
        XCTAssertEqual(back.raised, raised.sorted())
        XCTAssertEqual(back.species, "koromon")
        // An app before step 27 sends no list.
        XCTAssertNil(try BattleCode.decode(code("koromon", raised: nil), catalog: catalog, now: t0).raised)
        // Everything raised fits in a code a message can carry.
        let all = code("koromon", raised: DigimonCatalog.codeOrder)
        XCTAssertLessThan(all.count, 420, all)
        XCTAssertEqual(try BattleCode.decode(all, catalog: catalog, now: t0).raised?.count, Set(catalog.lines.values.flatMap(\.members)).count)
    }

    func testAPartnerRaisedBeforeIsEnoughForTheMerge() throws {
        var s = waitingWarGreymon()
        // The friend raises a Koromon now: it fits nothing, but Metal Garurumon was raised before.
        let (partner, events) = try engine.jogress(&s, code: code("koromon", raised: ["koromon", "metalgarurumon"]), at: t0)
        XCTAssertEqual(events.first, .jogressed(from: "wargreymon", partner: "metalgarurumon", to: "omegamon"))
        XCTAssertEqual(partner.species, "metalgarurumon", "the scene shows the partner it merged with")
        XCTAssertEqual(s.partner.speciesKey, "omegamon")
    }

    func testWithoutAFittingOneRaisedItStillDoesNotFit() {
        var s = waitingWarGreymon()
        XCTAssertThrowsError(try engine.jogress(&s, code: code("koromon", raised: ["koromon", "agumon"]), at: t0)) {
            XCTAssertEqual($0 as? JogressError, .partnerDoesNotFit(species: "koromon"))
        }
        XCTAssertThrowsError(try engine.jogress(&s, code: code("koromon", raised: nil), at: t0), "an old code: the one raised now only")
        XCTAssertEqual(s.partner.speciesKey, "wargreymon")
    }

    func testTheOneRaisedNowComesFirst() throws {
        // Greymon has more than one Jogress route. The friend raises now a Digimon that fits only the last
        // route and raised before one that fits the first: the one raised now decides.
        var s = DigimonState.newEgg(lineID: "agumon")
        s.partner.speciesKey = "greymon"; s.partner.level = .adult; s.partner.path = ["greymon"]; s.dex = ["greymon"]
        s.partner.stageStartedAt = t0.addingTimeInterval(-3 * 24 * 3600)
        s.partner.stageExp = engine.growth.threshold(for: .adult) - 1
        engine.addUsage(&s, tokens: 200_000, provider: "claude_code", at: t0)
        XCTAssertTrue(engine.isJogressOpen(s))
        let routes = engine.jogressOptions(for: s)
        XCTAssertGreaterThan(routes.count, 1, "\(routes)")
        let all = catalog.lines.values.flatMap(\.members).compactMap(catalog.species)
        let first = try XCTUnwrap(routes.first), last = try XCTUnwrap(routes.last)
        let now = try XCTUnwrap(all.first { sp in last.accepts(sp) && !routes.dropLast().contains { $0.accepts(sp) } })
        let before = try XCTUnwrap(all.first { first.accepts($0) })
        XCTAssertNotEqual(first.to, last.to)
        let (_, events) = try engine.jogress(&s, code: code(now.key, raised: [now.key, before.key]), at: t0)
        XCTAssertEqual(events.first, .jogressed(from: "greymon", partner: now.key, to: last.to))
    }

    func testMyCodeListsWhatIRaisedAndFollowsTheDex() throws {
        var s = DigimonState.newEgg(lineID: "agumon")
        s.partner.speciesKey = "agumon"; s.partner.level = .child; s.partner.path = ["agumon"]
        s.dex = ["botamon", "koromon", "agumon"]
        let first = try XCTUnwrap(engine.myFighter(&s, at: t0))
        XCTAssertEqual(first.raised, ["agumon", "botamon", "koromon"])
        s.dex.insert("gabumon")
        XCTAssertEqual(engine.myFighter(&s, at: t0)?.raised, ["agumon", "botamon", "gabumon", "koromon"], "not a stale saved code")
    }

    /// The order is what old and new apps read the bits by: it may grow at the end, never change.
    func testTheCodeOrderOnlyGrowsAtTheEnd() {
        let order = DigimonCatalog.codeOrder
        XCTAssertEqual(order.count, Set(order).count, "a key twice")
        let species = Set(catalog.lines.values.flatMap(\.members))
        XCTAssertTrue(species.isSubset(of: Set(order)), "species without a place: \(species.subtracting(order).sorted())")
        let first = order.prefix(636).joined(separator: " ")
        let hash = SHA256.hash(data: Data(first.utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(String(hash.prefix(16)), "dad1a8e0389696cc", "the first 636 places changed: codes of other versions would read wrong")
    }

    func testBitsPastTheOrderFromANewerAppAreLeftOut() {
        let order = DigimonCatalog.codeOrder
        var bytes = [UInt8](repeating: 0, count: (order.count + 7) / 8 + 4)
        bytes[0] = 1                     // order[0]
        bytes[bytes.count - 1] = 0x80    // a place this app does not have yet
        let text = Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        XCTAssertEqual(BattleCode.raised(fromBits: text, catalog: catalog), [order[0]])
    }
}
