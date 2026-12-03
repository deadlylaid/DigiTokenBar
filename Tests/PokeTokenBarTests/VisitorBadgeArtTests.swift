import XCTest
@testable import PokeTokenBar

/// The visitor's pixel icons (docs/digimon/step29-home-tidy.md): a crystal for each rarer tier and a NEW tag.
final class VisitorBadgeArtTests: XCTestCase {
    func testEveryRarerTierHasItsOwnCrystalAndACommonOneNone() {
        XCTAssertNil(VisitorBadgeArt.crystal(.common))
        let crystals = VisitorTier.allCases.compactMap(VisitorBadgeArt.crystal)
        XCTAssertEqual(crystals.count, 3)
        XCTAssertEqual(Set(crystals.map { $0.joined(separator: "/") }).count, 3, "each tier its own")
    }

    func testTheMapsAreRectanglesInThePaletteAndFitTheRow() {
        for rows in VisitorTier.allCases.compactMap(VisitorBadgeArt.crystal) + [VisitorBadgeArt.new] {
            XCTAssertEqual(Set(rows.map(\.count)).count, 1, "\(rows.first ?? "") rows differ in width")
            for ch in rows.joined() where ch != "." {
                XCTAssertNotNil(VisitorBadgeArt.palette[ch], "no colour for \(ch)")
            }
            XCTAssertLessThanOrEqual(rows.count, 12, "taller than the visitor row's icon frame")
        }
    }
}
