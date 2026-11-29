import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// The dex's move demo (docs/digimon/step24-dex-move-demo.md): a scene of its own shows the chosen Digimon
/// using its move on a training target again and again, and nothing else (no walks, idle activities or bugs).
@MainActor
final class DigimonMoveDemoTests: XCTestCase {
    func testTheDemoAttacksATrainingTargetAgainAndAgain() async throws {
        let scene = DigimonScene(mode: .popover)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 320, height: 110), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 320, height: 110)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        scene.sprite(key: "greymon", dataURI: "data:image/png;base64," + png.base64EncodedString())
        scene.apply(["key": "greymon", "line": "agumon", "stage": 4, "sleeping": false, "lang": "ko", "still": true])
        scene.command(["type": "demo"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet && !!pet.demoMode")) as? Bool ?? false
        }
        XCTAssertTrue(ready, "the demo did not start")
        let text = try await scene.webView.evaluateJavaScript("""
        (() => {
          let attacks = 0, was = pet.state, shots = new Set(), acts = 0, hits = 0, x0 = pet.x, moved = 0;
          for (let i = 0; i < 300; i++) {
            pet.update(30);
            if (pet.state === 'attack' && was !== 'attack') attacks++;
            was = pet.state;
            for (const s of pet.shots) shots.add(s);
            if (pet.act || pet.state === 'act') acts++;
            if (pet.bug && pet.bug.hit > 0) hits++;
            moved = Math.max(moved, Math.abs(pet.x - x0));
          }
          return JSON.stringify({attacks, shots: shots.size, acts, hits, moved, move: pet.callout ? pet.callout.text : null,
                                 target: !!pet.bug && !pet.bug.dead && pet.bug.dir === 0});
        })()
        """) as? String
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
        XCTAssertGreaterThanOrEqual(r["attacks"] as? Int ?? 0, 3, "the move again and again in 9 seconds")
        XCTAssertGreaterThanOrEqual(r["shots"] as? Int ?? 0, 3)
        XCTAssertGreaterThan(r["hits"] as? Int ?? 0, 0, "it lands on the target")
        XCTAssertEqual(r["target"] as? Bool, true, "the target stays, still and standing")
        XCTAssertEqual(r["acts"] as? Int, 0, "no idle activity")
        XCTAssertLessThan(r["moved"] as? Double ?? 99, 30, "no walking off")
    }
}
