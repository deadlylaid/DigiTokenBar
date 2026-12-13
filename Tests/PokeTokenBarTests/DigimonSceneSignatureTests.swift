import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Signature moves (docs/digimon/step21-signature-moves.md): twenty famous Ultimates' moves are drawn as
/// their own effect on top of their shape's rules: a charge before the release, a volley, the projectile
/// and the impact. Each looks unlike its shape's plain look, grows with the stage, and flies and lands in a
/// battle with all its shots.
@MainActor
final class DigimonSceneSignatureTests: XCTestCase {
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
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        let uri = "data:image/png;base64," + png.base64EncodedString()
        scene.sprite(key: "me", dataURI: uri)
        scene.sprite(key: "foe", dataURI: uri)
        scene.apply(["key": "me", "line": "agumon", "stage": 6, "sleeping": false, "lang": "ko"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await js(scene, "typeof pet !== 'undefined' && !!pet && !!assets.foe")) as? Bool ?? false
        }
        XCTAssertTrue(ready, "the scene did not start")
        try await body(scene)
    }

    /// The signature moves in the data with their shape and form, keyed by signature (one species each).
    private func signatures(_ scene: DigimonScene) async throws -> [String: [String: Any]] {
        let r = try await json(scene, """
        (() => { const out = {};
          for (const [key, m] of Object.entries(MOVES)) if (m.sig && !out[m.sig]) out[m.sig] = {key, kind: m.kind, form: m.form || null};
          return JSON.stringify(out); })()
        """)
        return r.compactMapValues { $0 as? [String: Any] }
    }

    func testEverySignatureLooksItsOwnGrowsAndCharges() async throws {
        try await scene { scene in
            let sigs = try await signatures(scene)
            XCTAssertEqual(sigs.count, 54)   // steps 36 and 37 added fourteen the user picked
            let seen = try await json(scene, """
            (() => {
              const W = pet.worldW, rnd = Math.random, cw = pet.cv.width;
              let base = null;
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
              const shoot = (m, sig, st) => {
                const s = pet.shotFrom(m.kind, pet.x, pet.bb(), 1, S.line, 0, 0, 0, null, st, m.form, sig);
                s.ox = W * .4; s.x = W * .72; s.t = 120;
                pet.shots = [s]; pet.booms = []; pet.rings = [];
                const shot = paint();
                // The same shot in the same colors without its signature: its own drawing must be what shows.
                const own = s.sig; s.sig = null; const bare = paint(); s.sig = own;
                pet.shots = []; pet.boom(s.x, s.y, s); pet.booms.forEach(b => b.t = (b.life || 320) * .3);
                const boom = paint();
                pet.booms.forEach(b => b.sig = null); const bareBoom = paint();
                pet.booms = []; pet.rings = [];
                return {shot, boom, ownShot: shot.sig !== bare.sig, ownBoom: boom.sig !== bareBoom.sig};
              };
              const out = {};
              for (const [key, m] of Object.entries(MOVES)) {
                if (!m.sig || out[m.sig]) continue;
                const plain = shoot(m, null, 6), o = {plain: plain.shot, child: shoot(m, m.sig, 3), ultimate: shoot(m, m.sig, 6)};
                // The charge: the attack's wind-up drawn with and without the signature.
                if (SIGS[m.sig].charge) {
                  const at = (sig) => { pet.shots = []; pet.booms = []; pet.enter('attack', {kind: m.kind, form: m.form, sig}); pet.t = ((sig && SIGS[sig].time) || TIMING[m.kind])[0] * .85; return paint(); };
                  o.charge = at(m.sig); o.noCharge = at(null);
                  pet.enter('idle', {dur: 99999});
                }
                out[m.sig] = o;
              }
              return JSON.stringify(out);
            })()
            """)
            for sig in sigs.keys.sorted() {
                let o = try XCTUnwrap(seen[sig] as? [String: Any])
                let plain = try XCTUnwrap(o["plain"] as? [String: Any])
                let ult = try XCTUnwrap((o["ultimate"] as? [String: Any])?["shot"] as? [String: Any])
                XCTAssertGreaterThan(ult["n"] as? Int ?? 0, 10, "\(sig) draws a projectile")
                XCTAssertNotEqual(ult["sig"] as? Int, plain["sig"] as? Int, "\(sig) looks unlike its plain shape")
                let ultimate = try XCTUnwrap(o["ultimate"] as? [String: Any])
                XCTAssertEqual(ultimate["ownShot"] as? Bool, true, "\(sig) draws its own projectile, not its shape's in its colors")
                XCTAssertEqual(ultimate["ownBoom"] as? Bool, true, "\(sig) draws its own impact, not its shape's in its colors")
                for part in ["shot", "boom"] {
                    let a = try XCTUnwrap((o["child"] as? [String: Any])?[part] as? [String: Double])
                    let b = try XCTUnwrap((o["ultimate"] as? [String: Any])?[part] as? [String: Double])
                    XCTAssertGreaterThan(a["n"] ?? 0, 0, "\(sig) \(part) is drawn")
                    XCTAssertGreaterThan(b["n"] ?? 0, (a["n"] ?? 0) * 1.5, "\(sig) \(part) grows: \(a) -> \(b)")
                    XCTAssertGreaterThan(max((b["w"] ?? 0) / max(1, a["w"] ?? 0), (b["h"] ?? 0) / max(1, a["h"] ?? 0)), 1.3,
                                         "\(sig) \(part) gets wider or taller: \(a) -> \(b)")
                }
                if let charge = o["charge"] as? [String: Any], let none = o["noCharge"] as? [String: Any] {
                    XCTAssertNotEqual(charge["sig"] as? Int, none["sig"] as? Int, "\(sig): its charge is drawn")
                }
            }
        }
    }

    func testEverySignatureFliesAndLandsInABattle() async throws {
        try await scene { scene in
            let sigs = try await signatures(scene)
            let names = sigs.keys.sorted()
            for (i, mine) in names.enumerated() {
                let theirs = names[(i + 1) % names.count]
                let r = try await json(scene, """
                (() => {
                  const pick = sig => { for (const m of Object.values(MOVES)) if (m.sig === sig) return m; };
                  MOVES.me = pick('\(mine)'); MOVES.foe = pick('\(theirs)');
                  pet.fight = null; pet.shots = []; pet.booms = []; pet.bug = null; pet.bugIn = 1e9; pet.guests = []; pet.guest = null;
                  pet.afterFight = []; pet.enter('idle', {dur: 99999});
                  app.cmd({type: 'battle', foe: 'foe', won: true, rounds: [{a: 'me', hit: true}, {a: 'foe', hit: true}]});
                  const shots = {me: new Set(), foe: new Set()}, booms = [], held = [];
                  for (let i = 0; i < 300; i++) {
                    pet.update(33);
                    for (const s of pet.shots) if (s.duel) {
                      shots[s.mine ? 'me' : 'foe'].add(s);
                      if (s.hold !== undefined && !held.includes(s.sig)) held.push(s.sig);
                    }
                    for (const b of pet.booms) if (b.sig && !booms.includes(b.sig)) booms.push(b.sig);
                  }
                  const sigsOf = set => [...new Set([...set].map(s => s.sig))];
                  const volley = sig => (SIGS[sig].volley || [1])[0];
                  return JSON.stringify({me: sigsOf(shots.me), foe: sigsOf(shots.foe), meCount: shots.me.size, foeCount: shots.foe.size,
                                         meVolley: volley('\(mine)'), foeVolley: volley('\(theirs)'), booms, held,
                                         meLinger: !!SIGS['\(mine)'].linger, fight: !!pet.fight});
                })()
                """)
                let label = "\(mine) vs \(theirs)"
                XCTAssertEqual(r["me"] as? [String], [mine], label)
                XCTAssertEqual(r["foe"] as? [String], [theirs], label)
                XCTAssertEqual(r["meCount"] as? Int, r["meVolley"] as? Int, "\(label): my volley")
                XCTAssertEqual(r["foeCount"] as? Int, r["foeVolley"] as? Int, "\(label): the foe's volley")
                XCTAssertTrue(Set(r["booms"] as? [String] ?? []).isSuperset(of: [mine, theirs]), "\(label): both land, got \(r["booms"] ?? "")")
                if r["meLinger"] as? Bool == true { XCTAssertTrue((r["held"] as? [String] ?? []).contains(mine), "\(label): it lingers where it struck") }
                XCTAssertEqual(r["fight"] as? Bool, false, "\(label): the battle ends")
            }
        }
    }
}
