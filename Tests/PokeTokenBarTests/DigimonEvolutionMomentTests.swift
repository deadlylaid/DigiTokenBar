import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// An evolution is the biggest moment (docs/digimon/step30-character-first.md): the scene darkens while it
/// flickers, a ring at the change, the new name across the top, and nothing else speaks over it.
@MainActor
final class DigimonEvolutionMomentTests: XCTestCase {
    func testTheTitleSaysTheNewForm() {
        let t = DigimonText(.ko)
        XCTAssertEqual(t.evolvedBanner("그레이몬"), "그레이몬으로 진화!")
        XCTAssertEqual(t.evolvedBanner("가루몬"), "가루몬으로 진화!")
        XCTAssertEqual(t.evolvedBanner("메가드라몬"), "메가드라몬으로 진화!")
        XCTAssertEqual(t.evolvedBanner("코로모"), "코로모로 진화!", "로 after a vowel")
        XCTAssertEqual(t.evolvedBanner("타일"), "타일로 진화!", "로 after ㄹ")
        XCTAssertEqual(t.hatchedBanner("아구몬"), "아구몬 탄생!")
        XCTAssertEqual(DigimonText(.en).evolvedBanner("Greymon"), "Evolved into Greymon!")
        XCTAssertEqual(DigimonSceneHub.evolveCommand(key: "greymon", golden: false, title: "그레이몬으로 진화!")["title"] as? String,
                       "그레이몬으로 진화!")
    }

    func testTheSceneMakesAMomentOfIt() async throws {
        let scene = DigimonScene(mode: .popover)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 360, height: 168), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 360, height: 168)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        for key in ["agumon", "greymon"] { scene.sprite(key: key, dataURI: "data:image/png;base64," + png.base64EncodedString()) }
        scene.apply(["key": "agumon", "line": "agumon", "stage": 3, "sleeping": false, "lang": "ko"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet && !!assets['greymon']")) as? Bool ?? false
        }
        XCTAssertTrue(ready)
        let text = try await scene.webView.evaluateJavaScript("""
        (() => {
          pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999}); pet.callout = {text: '냠냠!', t: 0, life: 9000};
          app.cmd({type: 'evolve', key: 'greymon', title: '그레이몬으로 진화!'});
          let dim = 0, ring = 0, title = null, spokeOver = false; const gathered = new Set();
          for (let i = 0; i < 200; i++) {
            pet.update(30);
            if (pet.state === 'evolve' && !pet.d.swapped) for (const p of pet.parts) if (p.life === 560) gathered.add(p);
            dim = Math.max(dim, pet.dim); ring = Math.max(ring, pet.rings.length);
            if (pet.banner) title = pet.banner.text;
            if (pet.state === 'evolve' && pet.callout) spokeOver = true;
          }
          return JSON.stringify({dim, ring, title, gathered: gathered.size, spokeOver, key: pet.key, state: pet.state});
        })()
        """) as? String
        let r = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
        XCTAssertGreaterThan(r["dim"] as? Double ?? 0, 0.5, "the scene darkens")
        XCTAssertGreaterThan(r["gathered"] as? Int ?? 0, 10, "specks gather")
        XCTAssertEqual(r["ring"] as? Int, 1, "a ring at the change")
        XCTAssertEqual(r["title"] as? String, "그레이몬으로 진화!")
        XCTAssertEqual(r["spokeOver"] as? Bool, false, "nothing else speaks over it")
        XCTAssertEqual(r["key"] as? String, "greymon")
        XCTAssertNotEqual(r["state"] as? String, "evolve", "and it ends by itself")
    }
}
