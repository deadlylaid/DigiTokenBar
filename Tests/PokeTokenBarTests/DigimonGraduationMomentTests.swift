import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// A graduation is a moment of its own (docs/digimon/step31-next-round.md): a goodbye, the forms it grew
/// through flashing by from the first, its title, and it rises before the new egg comes.
@MainActor
final class DigimonGraduationMomentTests: XCTestCase {
    func testTheWordsAndHowLongItTakes() {
        XCTAssertEqual(DigimonText(.ko).graduatedBanner("워그레이몬"), "워그레이몬 졸업!")
        XCTAssertEqual(DigimonText(.en).graduatedBanner("War Greymon"), "War Greymon graduated!")
        XCTAssertEqual(DigimonSceneHub.graduationSeconds(6), 1.4 + 2.7 + 2.2 + 0.4, accuracy: 0.001)
    }

    func testTheFormsFlashByThenItsTitle() async throws {
        let scene = DigimonScene(mode: .popover)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 360, height: 168), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 360, height: 168)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        let path = ["botamon", "koromon", "agumon", "greymon"]
        for key in path { scene.sprite(key: key, dataURI: "data:image/png;base64," + png.base64EncodedString()) }
        scene.apply(["key": "greymon", "line": "agumon", "stage": 4, "sleeping": false, "lang": "ko"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet && !!assets['botamon']")) as? Bool ?? false
        }
        XCTAssertTrue(ready)
        let text = try await scene.webView.evaluateJavaScript("""
        (() => {
          pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999});
          app.cmd({type: 'graduate', path: ['botamon', 'koromon', 'agumon', 'greymon'], say: '고마웠어! 또 만나!', title: '그레이몬 졸업!'});
          const said = pet.callout && pet.callout.text, shown = []; let title = null, rose = 0;
          for (let i = 0; i < 300; i++) {
            pet.update(30);
            if (pet.state === 'graduate' && pet.d.shown >= 0 && shown.at(-1) !== pet.key && !pet.d.done) shown.push(pet.key);
            if (pet.banner) title = pet.banner.text;
            rose = Math.max(rose, pet.y);
          }
          return JSON.stringify({said, shown, title, rose, key: pet.key, state: pet.state});
        })()
        """) as? String
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
        XCTAssertEqual(r["said"] as? String, "고마웠어! 또 만나!")
        XCTAssertEqual(r["shown"] as? [String], path, "every form it grew through, from the first")
        XCTAssertEqual(r["title"] as? String, "그레이몬 졸업!")
        XCTAssertGreaterThan(r["rose"] as? Double ?? 0, 10, "it rises")
        XCTAssertEqual(r["key"] as? String, "greymon", "back to its last form for the new egg")
        XCTAssertNotEqual(r["state"] as? String, "graduate", "and it ends by itself")
    }
}
