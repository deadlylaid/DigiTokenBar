import XCTest
@testable import PokeTokenBar

/// Step 32: the dex shows a line as an evolution tree, and a Digimon's card opens up as the user meets,
/// raises and graduates it.
final class DigimonDexTreeTests: XCTestCase {
    private let engine = EvolutionEngine()
    private var catalog: DigimonCatalog { engine.catalog }
    private let day = Date(timeIntervalSince1970: 1_790_000_000)

    private func entry(_ key: String, seen: Bool = false, sighted: Bool = false, from: [String] = [],
                       to: [String] = []) throws -> DigimonDex.Entry {
        DigimonDex.Entry(species: try XCTUnwrap(catalog.species(key)), seen: seen, sighted: sighted, secret: nil,
                         previous: from.map { .init(key: $0, discovered: false) },
                         next: to.map { .init(key: $0, discovered: false) })
    }

    private func agumonTree(_ edit: (inout DigimonState) -> Void = { _ in }) -> DigimonDexTree {
        var state = DigimonState.newEgg(lineID: "agumon")
        edit(&state)
        let line = catalog.lines["agumon"]!
        return DigimonDexTree(rows: DigimonDex.rows(for: line, state: state, catalog: catalog, rules: engine.rules),
                              state: state, lineID: "agumon")
    }

    // MARK: Order

    func testALevelFollowsWhereItsParentsSit() throws {
        // Botamon left, Koromon right above; the child of Koromon is listed first but goes right.
        let rows = [
            DigimonDex.Row(level: .babyI, entries: [try entry("botamon"), try entry("punimon")]),
            DigimonDex.Row(level: .babyII, entries: [try entry("tunomon", from: ["punimon"]),
                                                     try entry("koromon", from: ["botamon"])]),
        ]
        let ordered = DigimonDexTree.ordered(rows)
        XCTAssertEqual(ordered[0].entries.map(\.id), ["botamon", "punimon"], "the first level keeps its order")
        XCTAssertEqual(ordered[1].entries.map(\.id), ["koromon", "tunomon"])
    }

    func testOrderingKeepsEveryMemberOnceInEveryLine() {
        let state = DigimonState.newEgg(lineID: "agumon")
        for line in catalog.lines.values {
            let rows = DigimonDex.rows(for: line, state: state, catalog: catalog, rules: engine.rules)
            let tree = DigimonDexTree(rows: rows, state: state, lineID: line.id)
            XCTAssertEqual(tree.rows.map(\.level), rows.map(\.level), line.id)
            for (a, b) in zip(tree.rows, rows) {
                XCTAssertEqual(Set(a.entries.map(\.id)), Set(b.entries.map(\.id)), line.id)
                XCTAssertEqual(a.entries.count, b.entries.count, line.id)
            }
            let shown = Set(rows.flatMap(\.entries).map(\.id))
            for edge in tree.edges {
                XCTAssertTrue(shown.contains(edge.from) && shown.contains(edge.to), "\(line.id): \(edge)")
            }
            XCTAssertEqual(Set(tree.edges.map { "\($0.from)>\($0.to)" }).count, tree.edges.count, "\(line.id): no line twice")
        }
    }

    // MARK: Routes

    func testAGraduatesRouteAndThePartnersAreWalked() {
        let tree = agumonTree {
            $0.graduates = [GraduateRecord(lineID: "agumon", path: ["botamon", "koromon", "agumon", "greymon"], graduatedAt: day)]
            $0.partner.path = ["botamon", "koromon"]
        }
        let walked = Set(tree.edges.filter(\.walked).map { "\($0.from)>\($0.to)" })
        XCTAssertEqual(walked, ["botamon>koromon", "koromon>agumon", "agumon>greymon"])
        XCTAssertFalse(tree.edges.isEmpty)
        XCTAssertTrue(tree.edges.contains { !$0.walked }, "the branches not taken are still drawn")
    }

    func testAnotherLinesGraduateWalksNothingHere() {
        let tree = agumonTree {
            $0.graduates = [GraduateRecord(lineID: "gabumon", path: ["botamon", "koromon", "agumon"], graduatedAt: day)]
            $0.partner.lineID = "gabumon"
            $0.partner.path = ["botamon", "koromon"]
        }
        XCTAssertFalse(tree.edges.contains(where: \.walked))
        XCTAssertTrue(tree.graduated.contains("agumon"), "a form graduated in any line counts as graduated")
    }

    // MARK: Layout

    func testPositionsFitTheWidthAndKeepLevelsApart() {
        let width: CGFloat = 276
        for line in catalog.lines.values {
            let state = DigimonState.newEgg(lineID: line.id)
            let tree = DigimonDexTree(rows: DigimonDex.rows(for: line, state: state, catalog: catalog, rules: engine.rules),
                                      state: state, lineID: line.id)
            let points = tree.positions(width: width, rowHeight: 46, maxStep: 40)
            let widest = tree.rows.map(\.entries.count).max() ?? 1
            let side = DigimonDexTree.nodeSize(width: width, widest: widest, maxStep: 40)
            XCTAssertGreaterThanOrEqual(side, 24, "\(line.id): pictures stay readable")
            for (r, row) in tree.rows.enumerated() {
                let xs = row.entries.compactMap { points[$0.id] }.filter { $0.y == 46 * (CGFloat(r) + 0.5) }.map(\.x)
                for x in xs { XCTAssertTrue(x - side / 2 >= 0 && x + side / 2 <= width, "\(line.id): inside the box") }
                for (a, b) in zip(xs, xs.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, side, "\(line.id): no overlap") }
            }
        }
    }

    // MARK: The card

    func testTheCardsStepsGoUpWithTheUser() throws {
        let graduated: Set<String> = ["greymon"]
        XCTAssertEqual(DigimonDexTier.of(try entry("agumon"), graduated: graduated), .unknown)
        XCTAssertEqual(DigimonDexTier.of(try entry("agumon", sighted: true), graduated: graduated), .met)
        XCTAssertEqual(DigimonDexTier.of(try entry("agumon", seen: true), graduated: graduated), .raised)
        XCTAssertEqual(DigimonDexTier.of(try entry("greymon", seen: true), graduated: graduated), .graduated)
    }

    func testTheRecordIsTheFirstGraduationAndHowMany() {
        let later = day.addingTimeInterval(86_400 * 9)
        let graduates = [
            GraduateRecord(lineID: "agumon", path: ["botamon", "koromon", "agumon", "greymon"], graduatedAt: later),
            GraduateRecord(lineID: "agumon", path: ["botamon", "koromon", "agumon", "geogreymon"], graduatedAt: day),
        ]
        XCTAssertEqual(DigimonDexRecord.of("agumon", graduates: graduates),
                       DigimonDexRecord(firstGraduation: day, graduations: 2))
        XCTAssertEqual(DigimonDexRecord.of("greymon", graduates: graduates),
                       DigimonDexRecord(firstGraduation: later, graduations: 1))
        XCTAssertNil(DigimonDexRecord.of("gabumon", graduates: graduates))
    }

    func testEveryStepSaysWhatComesNextUntilGraduated() {
        for language in [AppLanguage.ko, .en] {
            let t = DigimonText(language)
            XCTAssertNotNil(t.dexTierNext(.met))
            XCTAssertNotNil(t.dexTierNext(.raised))
            XCTAssertNil(t.dexTierNext(.graduated))
            XCTAssertFalse(t.dexGraduations(3).isEmpty)
        }
    }

    // MARK: Tabs

    func testTheDexHasThreeNamedTabsThatSurviveARestart() {
        XCTAssertEqual(DigimonDex.Section.allCases, [.tree, .badges, .album])
        // Saved by raw value: renaming a case would forget the user's tab.
        XCTAssertEqual(DigimonDex.Section.allCases.map(\.rawValue), ["tree", "badges", "album"])
        for language in [AppLanguage.ko, .en] {
            let names = DigimonDex.Section.allCases.map(DigimonText(language).dexSection)
            XCTAssertEqual(Set(names).count, 3)
            XCTAssertFalse(names.contains(""))
        }
    }
}
