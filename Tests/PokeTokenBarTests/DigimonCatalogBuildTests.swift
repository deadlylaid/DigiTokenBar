import XCTest

/// The generated catalog must stay in small array literals (tools/digimon/gen_catalog.py, `emit_array`).
/// The compiler type-checks an array literal as one expression: with all ~1,700 evolutions in one literal a
/// release build took 16.5 GB in one compiler process and a test build 19 GB (2026-11-30). In parts of at
/// most 100 entries it is about 2 GB.
final class DigimonCatalogBuildTests: XCTestCase {
    func testTheGeneratedCatalogIsInPartsOfAtMostAHundred() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/PokeTokenBar/Digimon/DigimonCatalogData.swift")
        let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
        var part: String?, counts: [String: Int] = [:]
        for line in lines {
            XCTAssertFalse(line.hasPrefix("    static let ") && line.hasSuffix("= ["), "one whole array literal: \(line)")
            if let m = line.firstMatch(of: /^    private static func (\w+Part\d+)\(\)/) { part = String(m.1); counts[part!] = 0 }
            else if line == "    }" { part = nil }
            else if let p = part, line.hasPrefix("            "), !line.hasPrefix("             ") { counts[p, default: 0] += 1 }
        }
        XCTAssertGreaterThanOrEqual(counts.count, 20, "the parts were not found")
        XCTAssertEqual(counts.values.reduce(0, +), 636 + 1741 + 22 + 40, "entries in the parts (catalog sizes changed?)")
        let big = counts.filter { $0.value > 100 }.keys.sorted()
        XCTAssertEqual(big, [], "parts over 100 entries")
    }
}
