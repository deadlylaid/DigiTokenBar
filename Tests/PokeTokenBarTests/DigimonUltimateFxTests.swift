import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Step 35 (docs/digimon/step35-ultimate-moves.md): a Perfect's and an Ultimate's moves get a charge-up and a
/// shockwave, and an Ultimate's sword or claw move a grander form of its own shape.
@MainActor
final class DigimonUltimateFxTests: XCTestCase {
    private var window: NSWindow?

    private func scene(stage: Int, key: String = "agumon") async throws -> DigimonScene {
        let scene = DigimonScene(mode: .popover)
        let w = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 360, height: 168), styleMask: .borderless,
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 360, height: 168)
        w.contentView = scene.webView
        w.orderFront(nil)
        window = w
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        scene.sprite(key: key, dataURI: "data:image/png;base64," + png.base64EncodedString())
        scene.apply(["key": key, "line": "agumon", "stage": stage, "sleeping": false, "lang": "ko", "still": true])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet")) as? Bool ?? false
        }
        XCTAssertTrue(ready)
        return scene
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
    }

    private func js(_ scene: DigimonScene, _ code: String) async throws -> [String: Any] {
        let text = try await scene.webView.evaluateJavaScript("JSON.stringify((() => { \(code) })())") as? String
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
    }

    func testAnUltimatesSwordAndClawMovesTakeGranderFormsAndNothingElseChanges() async throws {
        let s = try await scene(stage: 6)
        let r = try await js(s, """
        return {slash: upForm('claw', 'slash', 6, null), stab: upForm('claw', 'stab', 6, null), claw: upForm('claw', null, 6, null),
                perfect: upForm('claw', 'slash', 5, null), sig: upForm('claw', 'slash', 6, 'omegablade') || null,
                fire: upForm('fire', 'breath', 6, null), shot: pet.shotFrom('claw', 0, pet.bb(), 1, 'agumon', 0, 0, 0, null, 6, 'stab').form,
                child: pet.shotFrom('claw', 0, pet.bb(), 1, 'agumon', 0, 0, 0, null, 3, 'stab').form};
        """)
        XCTAssertEqual(r["slash"] as? String, "crescent")
        XCTAssertEqual(r["stab"] as? String, "skyblade")
        XCTAssertEqual(r["claw"] as? String, "storm")
        XCTAssertEqual(r["perfect"] as? String, "slash", "only an Ultimate")
        XCTAssertEqual(r["sig"] as? String, "slash", "a signature keeps its own effect")
        XCTAssertEqual(r["fire"] as? String, "breath")
        XCTAssertEqual(r["shot"] as? String, "skyblade", "a battle foe's shot at its own stage too")
        XCTAssertEqual(r["child"] as? String, "stab")
    }

    func testThePowerUpComesFirstAndLastsByStage() async throws {
        for (stage, expected) in [(4, 0), (5, 260), (6, 520)] {
            let s = try await scene(stage: stage)
            let r = try await js(s, """
            pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999});
            pet.attack(); let firedAt = -1;
            for (let t = 0; t < 900 && firedAt < 0; t += 10) { pet.update(10); if (pet.shots.length) firedAt = t; }
            return {pu: pet.d.pu, firedAt, tier: pet.d.tier || 0};
            """)
            XCTAssertEqual(r["pu"] as? Int, expected, "stage \(stage)")
            let fired = try XCTUnwrap(r["firedAt"] as? Int)
            XCTAssertGreaterThanOrEqual(fired, expected, "stage \(stage): nothing fires during the charge-up")
            XCTAssertLessThan(fired, expected + 400)
            window?.close()
        }
    }

    func testTheShockwaveGrowsWithTheStageOncePerMove() async throws {
        let s = try await scene(stage: 6)
        let r = try await js(s, """
        const hit = size => { pet.rings = []; pet.flash = 0; pet.shake = 0; pet.parts = [];
          pet.boom(100, 40, {kind: 'claw', size, pal: ['#ffffff', '#c9f1ff', '#6fb7ff'], vx: 1, r: 4, n: 0}); return {rings: pet.rings.length, flash: pet.flash, parts: pet.parts.length}; };
        const child = hit(1), perfect = hit(1.7), ultimate = hit(2.1);
        pet.rings = []; pet.boom(100, 40, {kind: 'claw', size: 2.1, pal: ['#fff', '#fff', '#fff'], vx: 1, r: 4, n: 2}); const later = pet.rings.length;
        pet.rings = []; pet.boom(100, 40, {kind: 'missile', form: 'bullets', size: 2.1, pal: ['#fff', '#fff', '#fff'], vx: 1, r: 4, n: 0}); const bullet = pet.rings.length;
        return {child, perfect, ultimate, later, bullet};
        """)
        let child = try XCTUnwrap(r["child"] as? [String: Any]), perfect = try XCTUnwrap(r["perfect"] as? [String: Any])
        let ultimate = try XCTUnwrap(r["ultimate"] as? [String: Any])
        XCTAssertEqual(child["rings"] as? Int, 0)
        XCTAssertEqual(perfect["rings"] as? Int, 1)
        XCTAssertEqual(ultimate["rings"] as? Int, 2)
        XCTAssertGreaterThanOrEqual(ultimate["flash"] as? Double ?? 0, 0.32)
        XCTAssertGreaterThan(ultimate["parts"] as? Int ?? 0, perfect["parts"] as? Int ?? 0, "debris thrown up")
        XCTAssertEqual(r["later"] as? Int, 0, "a volley's later shots add no more rings")
        XCTAssertEqual(r["bullet"] as? Int, 0, "nor each bullet of a burst")
    }

    func testEveryNewFormFliesAndLandsWithoutErrors() async throws {
        let s = try await scene(stage: 6)
        let r = try await js(s, """
        const out = {};
        for (const form of ['crescent', 'storm', 'skyblade']) {
          pet.shots = []; pet.booms = [];
          const shot = pet.shotFrom('claw', pet.x, pet.bb(), 1, 'agumon', 0, 0, 0, null, 6, form);
          pet.shots.push(shot);
          for (let k = 0; k < 20; k++) { pet.update(16); pet.draw(); }
          pet.boom(shot.x, shot.y, shot);
          for (let k = 0; k < 40; k++) { pet.update(16); pet.draw(); }
          out[form] = shot.form;
        }
        return out;
        """)
        XCTAssertEqual(r["crescent"] as? String, "crescent")
        XCTAssertEqual(r["storm"] as? String, "storm")
        XCTAssertEqual(r["skyblade"] as? String, "skyblade")
    }

    /// Step 36: the impacts drawn for the moves the user picked stay long enough to see (an unknown one fell back to
    /// the shape's short burst, and the ice spikes were gone in a third of a second).
    func testThePickedSignaturesImpactsStayLongEnoughToSee() async throws {
        let s = try await scene(stage: 6)
        let r = try await js(s, """
        const out = {};
        for (const sig of ['gaiaforce', 'darkgaiaforce', 'brushbrandish', 'fenrirsword']) {
          pet.booms = [];
          pet.boom(100, 40, {kind: 'gaia', sig, size: 2.1, pal: SIGS[sig].pal, vx: 1, r: 4, n: 0});
          out[sig] = pet.booms[0].life;
        }
        return out;
        """)
        for sig in ["gaiaforce", "darkgaiaforce", "brushbrandish", "fenrirsword"] {
            XCTAssertGreaterThanOrEqual(r[sig] as? Int ?? 0, 800, sig)
        }
    }
}
