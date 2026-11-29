import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Hit reactions (docs/digimon/step23-more-effects.md): a target hit by a move reacts to its element: burn,
/// freeze, shock, poison, gloom, shine or wet, then recovers. The pet, a battle foe and a bug all react.
@MainActor
final class DigimonSceneReactionTests: XCTestCase {
    private func js(_ scene: DigimonScene, _ code: String) async throws -> Any? {
        try await scene.webView.evaluateJavaScript(code)
    }

    private func json(_ scene: DigimonScene, _ code: String) async throws -> [String: Any] {
        let text = try await js(scene, code) as? String
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
    }

    private func scene(_ body: (DigimonScene) async throws -> Void) async throws {
        let scene = DigimonScene(mode: .popover)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 360, height: 168), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 360, height: 168)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        let uri = "data:image/png;base64," + (try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))).base64EncodedString()
        scene.sprite(key: "me", dataURI: uri)
        scene.sprite(key: "foe", dataURI: uri)
        scene.apply(["key": "me", "line": "agumon", "stage": 4, "sleeping": false, "lang": "ko"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await js(scene, "typeof pet !== 'undefined' && !!pet && !!assets.foe")) as? Bool ?? false
        }
        XCTAssertTrue(ready, "the scene did not start")
        try await body(scene)
    }

    func testEachElementGivesItsReaction() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            JSON.stringify({
              fire: elementOf({kind: 'fire'}), heatBeam: elementOf({kind: 'beam', tint: 'heat'}), ice: elementOf({kind: 'ice'}),
              frost: elementOf({kind: 'wind', tint: 'frost'}), bolt: elementOf({kind: 'electric'}), poison: elementOf({kind: 'gas', tint: 'poison'}),
              dark: elementOf({kind: 'claw', tint: 'dark'}), holy: elementOf({kind: 'missile', tint: 'holy'}), water: elementOf({kind: 'water'}),
              plainClaw: elementOf({kind: 'claw'}), blueFire: elementOf({kind: 'fire', tint: 'blue'}), cocytus: elementOf({kind: 'ice', sig: 'cocytus'}),
              trump: elementOf({kind: 'missile', sig: 'trumpsword'})})
            """)
            let expected: [String: String] = ["fire": "burn", "heatBeam": "burn", "ice": "freeze", "frost": "freeze", "bolt": "shock",
                                              "poison": "poison", "dark": "gloom", "holy": "shine", "water": "wet", "cocytus": "freeze"]
            for (k, v) in expected { XCTAssertEqual(r[k] as? String, v, k) }
            XCTAssertTrue(r["plainClaw"] is NSNull, "a plain cut has no element")
            XCTAssertTrue(r["blueFire"] is NSNull, "a tint without an element (blue) gives none")
            XCTAssertTrue(r["trump"] is NSNull)
        }
    }

    /// In a battle the side that is hit reacts: a fire move burns the foe, an ice move freezes the pet. It wears off.
    func testABattleHitMakesTheTargetReactAndItWearsOff() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              MOVES.me = {ko: '나', en: 'Me', kind: 'fire'}; MOVES.foe = {ko: '너', en: 'You', kind: 'ice'};
              pet.bug = null; pet.bugIn = 1e9; pet.guests = []; pet.guest = null; pet.enter('idle', {dur: 99999});
              app.cmd({type: 'battle', foe: 'foe', won: true, rounds: [{a: 'me', hit: true}, {a: 'foe', hit: true}]});
              const seen = {me: null, foe: null};
              for (let i = 0; i < 260; i++) {
                pet.update(33);
                for (const who of ['me', 'foe']) if (pet.status && pet.status[who]) seen[who] = pet.status[who].el;
              }
              for (let i = 0; i < 60; i++) pet.update(33);
              return JSON.stringify({seen, left: Object.keys(pet.status || {}).length});
            })()
            """)
            let seen = try XCTUnwrap(r["seen"] as? [String: Any])
            XCTAssertEqual(seen["foe"] as? String, "burn")
            XCTAssertEqual(seen["me"] as? String, "freeze")
            XCTAssertEqual(r["left"] as? Int, 0, "reactions wear off")
        }
    }

    /// Every reaction paints something on the pet and around a bug.
    func testEveryReactionIsDrawn() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              const rnd = Math.random, cw = pet.cv.width;
              const snap = () => { pet.parts = []; pet.callout = null; Math.random = () => .5; pet.draw(); Math.random = rnd; return pet.ctx.getImageData(0, 0, cw, pet.cv.height).data; };
              const diff = (a, b) => { let n = 0; for (let i = 0; i < a.length; i += 4) if (a[i] !== b[i] || a[i + 1] !== b[i + 1] || a[i + 2] !== b[i + 2] || a[i + 3] !== b[i + 3]) n++; return n; };
              pet.enter('idle', {dur: 99999}); pet.bugIn = 1e9; pet.x = pet.worldW * .3;
              const out = {};
              for (const el of ['burn', 'freeze', 'shock', 'poison', 'gloom', 'shine', 'wet']) {
                pet.bug = null; pet.status = {}; const base = snap();
                pet.status = {me: {el, t: 120, life: REACT_LIFE}}; const onPet = diff(snap(), base);
                pet.status = {}; pet.bug = {x: pet.worldW * .75, dir: -1, t: 0, dead: false, noticed: true, big: true, sc: 2, hp: 3, hit: 0, golden: false};
                const bugBase = snap(); pet.bug.status = {el, t: 120, life: REACT_LIFE}; const onBug = diff(snap(), bugBase);
                out[el] = [onPet, onBug];
              }
              pet.bug = null; pet.status = {};
              return JSON.stringify(out);
            })()
            """)
            for el in ["burn", "freeze", "shock", "poison", "gloom", "shine", "wet"] {
                let counts = try XCTUnwrap(r[el] as? [Int])
                XCTAssertGreaterThan(counts[0], 10, "\(el) on the pet")
                XCTAssertGreaterThan(counts[1], 3, "\(el) around a bug")
            }
        }
    }
}
