import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Move forms (docs/digimon/step20-move-forms.md): the four crowded shapes (melee, claw, fire, missile)
/// have finer forms. Each form draws its own projectile, differs from its shape's plain look, grows with
/// the stage, and flies and lands in a battle with its own rules (a burst of bullets, a lobbed bomb, a
/// flame breath that lingers like a beam). A rocket still fires its two missiles.
@MainActor
final class DigimonSceneMoveFormTests: XCTestCase {
    private func js(_ scene: DigimonScene, _ code: String) async throws -> Any? {
        try await scene.webView.evaluateJavaScript(code)
    }

    private func json(_ scene: DigimonScene, _ code: String) async throws -> [String: Any] {
        let text = try await js(scene, code) as? String
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
    }

    /// A popover scene with two egg sprites, "me" (an Adult) and "foe", ready.
    private func scene(_ body: (DigimonScene) async throws -> Void) async throws {
        let scene = DigimonScene(mode: .popover)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 360, height: 168), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 360, height: 168)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        let uri = "data:image/png;base64," + png.base64EncodedString()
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

    private func forms(_ scene: DigimonScene) async throws -> [(kind: String, form: String)] {
        let table = try await json(scene, "JSON.stringify(FORMS)")
        return table.keys.sorted().flatMap { kind in ((table[kind] as? [String]) ?? []).map { (kind, $0) } }
    }

    func testEveryFormDrawsItsOwnLookAndGrowsWithTheStage() async throws {
        try await scene { scene in
            let all = try await forms(scene)
            XCTAssertEqual(all.count, 32)   // step 35 added an Ultimate's crescent, skyblade and storm
            let seen = try await json(scene, """
            (() => {
              const W = pet.worldW, rnd = Math.random, cw = pet.cv.width;
              let base = null;
              // What a shot or impact painted over the empty scene: pixels, width, height and a fingerprint.
              const paint = () => {
                pet.bug = null; pet.callout = null; pet.parts = []; pet.shake = 0; pet.flash = 0;
                Math.random = () => .5; pet.draw(); Math.random = rnd;
                const d = pet.ctx.getImageData(0, 0, cw, pet.cv.height).data;
                if (!base) { base = d; return {n: 0}; }
                let n = 0, x0 = 1e9, x1 = -1, y0 = 1e9, y1 = -1, h = 0;
                for (let i = 0; i < d.length; i += 4) {
                  if (d[i] === base[i] && d[i + 1] === base[i + 1] && d[i + 2] === base[i + 2] && d[i + 3] === base[i + 3]) continue;
                  const x = (i / 4) % cw, y = Math.floor(i / 4 / cw);
                  n++; x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
                  h = (h * 31 + i + d[i] * 7 + d[i + 1] * 13 + d[i + 2]) % 1000000007;
                }
                return {n, w: n ? x1 - x0 + 1 : 0, h: n ? y1 - y0 + 1 : 0, sig: h};
              };
              pet.enter('idle', {dur: 99999}); pet.shots = []; pet.booms = [];
              paint();
              const shoot = (kind, form, st) => {
                const s = pet.shotFrom(kind, pet.x, pet.bb(), 1, S.line, 0, 0, 0, null, st, form);
                s.ox = W * .45; s.x = W * .72; s.t = 120;
                pet.shots = [s]; pet.booms = []; pet.rings = [];   // an Ultimate's shockwave rings (step 35) stay out of the next one
                const shot = paint();
                pet.shots = []; pet.boom(s.x, s.y, s); pet.booms.forEach(b => b.t = (b.life || 320) * .3);
                const boom = paint();
                pet.booms = []; pet.rings = [];
                return {shot, boom, form: s.form};
              };
              const out = {};
              for (const kind of Object.keys(FORMS)) {
                out[kind] = {plain: shoot(kind, null, 4)};
                for (const form of FORMS[kind]) out[kind][form] = {child: shoot(kind, form, 3), adult: shoot(kind, form, 4), ultimate: shoot(kind, form, 6)};
              }
              out.wrong = shoot('fire', 'bullets', 4).form;   // a form of another shape is ignored
              return JSON.stringify(out);
            })()
            """)
            XCTAssertTrue(seen["wrong"] is NSNull, "a form of another shape is dropped")
            for (kind, form) in all {
                let k = try XCTUnwrap(seen[kind] as? [String: Any])
                let plain = try XCTUnwrap((k["plain"] as? [String: Any])?["shot"] as? [String: Any])
                let f = try XCTUnwrap(k[form] as? [String: Any])
                let adult = try XCTUnwrap(f["adult"] as? [String: Any])
                XCTAssertEqual(adult["form"] as? String, form)
                let shot = try XCTUnwrap(adult["shot"] as? [String: Any])
                XCTAssertGreaterThan(shot["n"] as? Int ?? 0, 4, "\(kind)/\(form) draws a projectile")
                XCTAssertNotEqual(shot["sig"] as? Int, plain["sig"] as? Int, "\(kind)/\(form) looks different from a plain \(kind)")
                for part in ["shot", "boom"] {
                    let a = try XCTUnwrap((f["child"] as? [String: Any])?[part] as? [String: Double])
                    let b = try XCTUnwrap((f["ultimate"] as? [String: Any])?[part] as? [String: Double])
                    XCTAssertGreaterThan(a["n"] ?? 0, 0, "\(kind)/\(form) \(part) is drawn")
                    XCTAssertGreaterThan(b["n"] ?? 0, (a["n"] ?? 0) * 1.5, "\(kind)/\(form) \(part) grows: \(a) -> \(b)")
                    XCTAssertGreaterThan(max((b["w"] ?? 0) / max(1, a["w"] ?? 0), (b["h"] ?? 0) / max(1, a["h"] ?? 0)), 1.3,
                                         "\(kind)/\(form) \(part) gets wider or taller: \(a) -> \(b)")
                }
            }
        }
    }

    /// Each form in a real battle: both sides throw their own form, a burst is five bullets a side, a bomb
    /// is lobbed, a flame breath lingers where it struck, and a plain rocket still fires two missiles.
    func testEveryFormFliesAndLandsInABattle() async throws {
        try await scene { scene in
            let all = try await forms(scene) + [(kind: "missile", form: "")]
            for (i, mine) in all.enumerated() {
                let theirs = all[(i + 1) % all.count]
                let me = mine.form.isEmpty ? "null" : "'\(mine.form)'", foe = theirs.form.isEmpty ? "null" : "'\(theirs.form)'"
                let r = try await json(scene, """
                (() => {
                  MOVES.me = {ko: '나', en: 'Me', kind: '\(mine.kind)', form: \(me)};
                  MOVES.foe = {ko: '너', en: 'You', kind: '\(theirs.kind)', form: \(foe)};
                  pet.fight = null; pet.shots = []; pet.booms = []; pet.bug = null; pet.bugIn = 1e9; pet.guests = []; pet.guest = null;
                  pet.afterFight = []; pet.enter('idle', {dur: 99999});
                  app.cmd({type: 'battle', foe: 'foe', won: true, rounds: [{a: 'me', hit: true}, {a: 'foe', hit: true}]});
                  const shots = {me: new Set(), foe: new Set()}, booms = [], held = [];
                  let lobbed = false, strikeY = 1e9;
                  for (let i = 0; i < 260; i++) {
                    pet.update(33);
                    for (const s of pet.shots) if (s.duel) {
                      shots[s.mine ? 'me' : 'foe'].add(s);
                      if (s.g) lobbed = true;
                      if (s.hold !== undefined && !held.includes(s.form || s.kind)) held.push(s.form || s.kind);
                    }
                    for (const b of pet.booms) {
                      const tag = b.form || b.kind; if (tag && !booms.includes(tag)) booms.push(tag);
                      if (b.form === 'strike') strikeY = Math.min(strikeY, b.y);   // where a lightning strike lands
                    }
                  }
                  const tags = set => [...new Set([...set].map(s => s.kind + '/' + (s.form || '')))];
                  return JSON.stringify({me: tags(shots.me), foe: tags(shots.foe), meCount: shots.me.size, foeCount: shots.foe.size,
                                         booms, held, lobbed, fight: !!pet.fight, strikeY, bodyTop: pet.ground() - (assets.foe.bb.b - assets.foe.bb.t)});
                })()
                """)
                let label = "\(mine.kind)/\(mine.form) vs \(theirs.kind)/\(theirs.form)"
                XCTAssertEqual(r["me"] as? [String], ["\(mine.kind)/\(mine.form)"], label)
                XCTAssertEqual(r["foe"] as? [String], ["\(theirs.kind)/\(theirs.form)"], label)
                XCTAssertEqual(r["fight"] as? Bool, false, "\(label): the battle ends")
                let booms = Set(r["booms"] as? [String] ?? [])
                for side in [mine, theirs] {
                    XCTAssertTrue(booms.contains(side.form.isEmpty ? side.kind : side.form) || booms.contains(side.kind),
                                  "\(label): \(side.kind)/\(side.form) lands, got \(booms)")
                }
                let expectedCount = { (f: (kind: String, form: String)) in
                    f.form == "bullets" ? 5 : f.form == "shard" || f.form == "orbs" ? 3 : f.form.isEmpty && f.kind == "missile" ? 2 : 1
                }
                XCTAssertEqual(r["meCount"] as? Int, expectedCount(mine), "\(label): my shots")
                XCTAssertEqual(r["foeCount"] as? Int, expectedCount(theirs), "\(label): the foe's shots")
                if mine.form == "strike" || theirs.form == "strike" {
                    // The bolt falls from its cloud onto the body, not into the sky where the cloud rides.
                    let y = try XCTUnwrap(r["strikeY"] as? Double), top = try XCTUnwrap(r["bodyTop"] as? Double)
                    XCTAssertGreaterThanOrEqual(y, top - 1, "\(label): a strike lands on the body")
                }
                if mine.form == "bomb" || theirs.form == "bomb" { XCTAssertEqual(r["lobbed"] as? Bool, true, "\(label): a bomb is lobbed") }
                if mine.form == "breath" || theirs.form == "breath" {
                    XCTAssertTrue((r["held"] as? [String] ?? []).contains("breath"), "\(label): a flame breath lingers where it struck")
                }
            }
        }
    }

    /// Variations (step 23): a combo strikes three times in turn, a claw's cuts tilted one way and then the
    /// other; a cross cuts twice at once, tilted apart into an X; a tilted cut is drawn tilted.
    func testACombosStrikesThreeTimesAndACrossCutsTwiceIntoAnX() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              const run = (me) => {
                MOVES.me = me; MOVES.foe = {ko: '너', en: 'You', kind: 'fire'};
                pet.fight = null; pet.shots = []; pet.booms = []; pet.bug = null; pet.bugIn = 1e9; pet.guests = []; pet.guest = null;
                pet.afterFight = []; pet.enter('idle', {dur: 99999});
                app.cmd({type: 'battle', foe: 'foe', won: true, rounds: [{a: 'me', hit: true}]});
                const mine = new Set(), booms = new Set();
                for (let i = 0; i < 200; i++) {
                  pet.update(33);
                  for (const s of pet.shots) if (s.duel && s.mine) mine.add(s);
                  for (const b of pet.booms) if (b.kind === me.kind) booms.add(b);
                }
                return {shots: mine.size, booms: booms.size, tilts: [...mine].map(s => Math.round(s.tilt * 100)), waits: [...mine].filter(s => s.wait !== undefined).length};
              };
              const punch = run({ko: '1', en: '1', kind: 'melee', form: 'punch', vary: 'combo'});
              const combo = run({ko: '2', en: '2', kind: 'claw', form: 'slash', vary: 'combo'});
              const cross = run({ko: '3', en: '3', kind: 'claw', form: 'slash', vary: 'cross'});
              const single = run({ko: '4', en: '4', kind: 'claw', form: 'slash'});
              // A tilted cut is drawn tilted: the same shot with and without its tilt differs.
              const s = pet.shotFrom('claw', pet.x, pet.bb(), 1, S.line, 0, 0, 0, null, 6, 'slash', null, 'cross');
              s.x = pet.worldW * .7; s.t = 120; pet.shots = [s]; pet.booms = []; pet.draw();
              const a = pet.ctx.getImageData(0, 0, pet.cv.width, pet.cv.height).data.join(',');
              s.tilt = 0; pet.draw();
              const b = pet.ctx.getImageData(0, 0, pet.cv.width, pet.cv.height).data.join(',');
              pet.shots = [];
              return JSON.stringify({punch, combo, cross, single, tiltDrawn: a !== b});
            })()
            """)
            let punch = try XCTUnwrap(r["punch"] as? [String: Any]), combo = try XCTUnwrap(r["combo"] as? [String: Any])
            let cross = try XCTUnwrap(r["cross"] as? [String: Any]), single = try XCTUnwrap(r["single"] as? [String: Any])
            XCTAssertEqual(punch["shots"] as? Int, 3, "a combo punches three times")
            XCTAssertEqual(punch["waits"] as? Int, 2, "one after another")
            XCTAssertEqual(combo["shots"] as? Int, 3)
            XCTAssertEqual(Set(combo["tilts"] as? [Int] ?? []), [30, -30], "cuts tilted one way, then the other")
            XCTAssertEqual(cross["shots"] as? Int, 2, "a cross cuts twice")
            XCTAssertEqual(cross["waits"] as? Int, 0, "at once")
            XCTAssertEqual(Set(cross["tilts"] as? [Int] ?? []), [55, -55], "tilted apart into an X")
            XCTAssertEqual(single["shots"] as? Int, 1)
            XCTAssertGreaterThanOrEqual(cross["booms"] as? Int ?? 0, 2, "both cuts land")
            XCTAssertEqual(r["tiltDrawn"] as? Bool, true)
        }
    }

    /// The pose follows the form: a charge throws the body much further forward than a plain punch.
    func testAChargeLungesFurtherThanAPunch() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              const lunge = form => {
                MOVES.me = {ko: '나', en: 'Me', kind: 'melee', form};
                pet.fight = null; pet.shots = []; pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999}); pet.lean = 0;
                pet.attack();
                let most = 0;
                for (let i = 0; i < 60 && pet.state === 'attack'; i++) { pet.update(16); most = Math.max(most, Math.abs(pet.lean)); }
                return most;
              };
              return JSON.stringify({plain: lunge(null), tackle: lunge('tackle'), kick: lunge('kick')});
            })()
            """)
            let plain = try XCTUnwrap(r["plain"] as? Double), tackle = try XCTUnwrap(r["tackle"] as? Double)
            XCTAssertGreaterThan(tackle, plain * 1.4, "a charge lunges further: \(r)")
            XCTAssertNotEqual(r["kick"] as? Double, plain, "a kick has its own pose")
        }
    }
}
