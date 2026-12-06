import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// The way it leans, shown by the Digimon (docs/digimon/step30-character-first.md): motes in the leading
/// attribute's color and now and then a word about the habit behind it, instead of bars on the home.
@MainActor
final class DigimonAuraTests: XCTestCase {
    private func hub(_ edit: (inout DigimonState) -> Void) throws -> DigimonSceneHub {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aura-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var s = DigimonState.newEgg(lineID: "agumon")
        edit(&s)
        let url = dir.appendingPathComponent("s.json")
        try JSONEncoder().encode(DigimonStore.Saved(digimon: s)).write(to: url)
        return DigimonSceneHub(digimon: DigimonStore(fileURL: url, clock: { Date() }))
    }

    func testALeaningDigimonSendsItsAuraAndAWordButNotTheAttributesName() throws {
        let child = try hub { s in
            s.partner.speciesKey = "agumon"; s.partner.level = .child; s.partner.path = ["agumon"]
            s.partner.stageStartedAt = Date().addingTimeInterval(-86_400)
        }
        let lead = try XCTUnwrap(child.digimon.tendencies.first(where: \.leading)?.attribute)
        let state = child.sceneState()
        XCTAssertEqual(state["aura"] as? String, lead.rawValue)
        let word = try XCTUnwrap(state["auraSay"] as? String)
        XCTAssertEqual(word, DigimonText(.ko).auraSay(lead))
        for attribute in [DigimonAttribute.vaccine, .data, .virus, .free] {
            let name = try XCTUnwrap(DigimonText(.ko).attribute(attribute))
            XCTAssertFalse(DigimonText(.ko).auraSay(attribute).contains(name), "the word names the habit, not \(name)")
        }
    }

    func testNoAuraForAnEggOrAnUltimate() throws {
        XCTAssertTrue(try hub { _ in }.sceneState()["aura"] is NSNull)
        let ultimate = try hub { s in s.partner.speciesKey = "wargreymon"; s.partner.level = .ultimate; s.partner.path = ["wargreymon"] }
        XCTAssertTrue(ultimate.sceneState()["aura"] is NSNull)
        XCTAssertTrue(ultimate.sceneState()["auraSay"] is NSNull)
    }

    func testTheSceneRaisesMotesAndSaysItsWordAtMostOnceInTenMinutes() async throws {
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
          pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999});
          for (let i = 0; i < 100; i++) pet.update(30);
          const without = pet.motes.length;
          app.apply({aura: 'virus', auraSay: '밤만 되면 힘이 솟아…'});
          for (let i = 0; i < 100; i++) pet.update(30);
          const motes = pet.motes.length, color = pet.motes[0] && pet.motes[0].c;
          let said = 0;
          for (let i = 0; i < 400; i++) { pet.callout = null; pet.next(); if (pet.callout && pet.callout.text === '밤만 되면 힘이 솟아…') said++; pet.clock += 1000; }
          return JSON.stringify({without, motes, color, said});
        })()
        """) as? String
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
        XCTAssertEqual(r["without"] as? Int, 0, "no leaning, no motes")
        XCTAssertGreaterThan(r["motes"] as? Int ?? 0, 0)
        XCTAssertEqual(r["color"] as? String, "#a35cff", "virus purple")
        // 400 seconds of scene time: at most one word (the gap is ten minutes), and it did come.
        XCTAssertEqual(r["said"] as? Int, 1)
    }
}
