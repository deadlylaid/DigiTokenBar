import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// Hand care (docs/digimon/step25-hand-care.md): the user can give a treat or throw a ball. It eats the meat
/// or chases and kicks the ball, then shows hearts; more than three of either in ten minutes and it says it
/// has had enough instead. Nothing is earned.
@MainActor
final class DigimonHandCareTests: XCTestCase {
    func testThreeInTenMinutesThenItHasHadEnoughUntilTheyPass() {
        var limit = DigimonSceneHub.CareLimit()
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(limit.record(t0))
        XCTAssertTrue(limit.record(t0.addingTimeInterval(60)))
        XCTAssertTrue(limit.record(t0.addingTimeInterval(120)))
        XCTAssertFalse(limit.record(t0.addingTimeInterval(180)), "a fourth within ten minutes")
        XCTAssertFalse(limit.record(t0.addingTimeInterval(599)))
        XCTAssertTrue(limit.record(t0.addingTimeInterval(601)), "the first one has passed")
    }

    /// A method of the scene's Pet defined twice silently loses the first: the hand care's `cheer` once hid
    /// behind the coding agent's `cheer`, and the other way round would have broken the agent's reaction.
    func testTheSceneDefinesEachPetMethodOnce() throws {
        let page = DigimonSceneHTML.page
        let start = try XCTUnwrap(page.range(of: "class Pet")).lowerBound
        let names = page[start...].matches(of: /\n  ([A-Za-z_]\w*)\([^)\n]*\) \{/).map { String($0.output.1) }
        XCTAssertGreaterThan(names.count, 50)
        let twice = Dictionary(grouping: names, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
        XCTAssertEqual(twice, [], "defined more than once")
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
        scene.sprite(key: "agumon", dataURI: "data:image/png;base64," + png.base64EncodedString())
        scene.apply(["key": "agumon", "line": "agumon", "stage": 3, "sleeping": false, "lang": "ko"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet")) as? Bool ?? false
        }
        XCTAssertTrue(ready, "the scene did not start")
        _ = try await scene.webView.evaluateJavaScript("pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999}); pet.x = pet.center(); true")
        try await body(scene)
    }

    private func json(_ scene: DigimonScene, _ code: String) async throws -> [String: Any] {
        let text = try await scene.webView.evaluateJavaScript(code) as? String
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(XCTUnwrap(text).utf8)) as? [String: Any])
    }

    func testATreatIsEatenAndEndsInHearts() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              app.cmd({type: 'treat', full: false, text: '냠냠!'});
              const meat = !!(pet.chip && pet.chip.meat); let ate = false, hearts = 0, said = null;
              for (let i = 0; i < 160; i++) {
                pet.update(30);
                if (pet.state === 'eat' && pet.chip && pet.chip.bites > 0) ate = true;
                hearts = Math.max(hearts, pet.loves.length);
                if (pet.callout) said = pet.callout.text;
              }
              return JSON.stringify({meat, ate, hearts, said, left: !!pet.chip});
            })()
            """)
            XCTAssertEqual(r["meat"] as? Bool, true, "meat, not the token coin")
            XCTAssertEqual(r["ate"] as? Bool, true)
            XCTAssertGreaterThan(r["hearts"] as? Int ?? 0, 0)
            XCTAssertEqual(r["said"] as? String, "냠냠!")
            XCTAssertEqual(r["left"] as? Bool, false, "nothing left over")
        }
    }

    func testABallIsChasedAndKickedAndEndsInHearts() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              app.cmd({type: 'toss', tired: false, text: '또 던져 줘!'});
              const a = pet.act, b = pet.bb(), start = a && a.ball ? Math.abs(a.ball.x - (pet.x + (b.l + b.r) / 2)) : 0;
              let kicks = 0, hearts = 0, said = null, moved = 0; const x0 = pet.x;
              for (let i = 0; i < 600; i++) {
                pet.update(30);
                if (pet.act && pet.act.kicks) kicks = Math.max(kicks, pet.act.kicks);
                hearts = Math.max(hearts, pet.loves.length);
                if (pet.callout) said = pet.callout.text;
                moved = Math.max(moved, Math.abs(pet.x - x0));
              }
              return JSON.stringify({thrown: !!(a && a.thrown), start, kicks, hearts, said, moved, done: !pet.act});
            })()
            """)
            XCTAssertEqual(r["thrown"] as? Bool, true)
            XCTAssertGreaterThan(r["start"] as? Double ?? 0, 30, "it comes from the far side")
            XCTAssertGreaterThan(r["moved"] as? Double ?? 0, 5, "it runs after the ball")
            XCTAssertGreaterThanOrEqual(r["kicks"] as? Int ?? 0, 1)
            XCTAssertGreaterThan(r["hearts"] as? Int ?? 0, 0)
            XCTAssertEqual(r["said"] as? String, "또 던져 줘!")
            XCTAssertEqual(r["done"] as? Bool, true, "the game ends by itself")
        }
    }

    /// The ball game, thrown or its own, looked jerky (2026-11-29): it followed where the ball was, so while
    /// the ball rolled slowly on it stopped and started on every frame (up to a hundred times a game), turned
    /// about when the ball flew over it, and turned its back on the ball to make a little room. Now it runs to
    /// where the ball will rest: one run and one stop per kick, and no turning straight back; and it kicks a ball
    /// that has rolled up to its foot instead of standing there until the ball is dead still. Many games, as
    /// the kicks are random: at the app's frame rate, at half of it, and with uneven frames as a busy Mac
    /// gives (where the guessed resting place drifts a little, and must not set it off again).
    func testTheBallIsChasedInOneRunPerKick() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              const worst = {stopStart: 0, flipBack: 0, extra: -99, kicks: 9, unfinished: 0, games: 0, lingered: 0};
              const frame = {16: () => 16, 33: () => 33, uneven: () => Math.random() < .05 ? 45 : 12 + Math.random() * 10};
              for (const step of [16, 33, 'uneven']) for (const how of ['toss', 'activity']) for (let n = 0; n < 20; n++) {
                pet.bug = null; pet.bugIn = 1e9; pet.enter('idle', {dur: 99999}); pet.loves = [];
                pet.x = pet.center() + (n % 7 - 3) * 18; pet.clampX();
                if (how === 'toss') app.cmd({type: 'toss', tired: false, text: ''}); else pet.startActivity('ball');
                let lastF = pet.facing, lastFlip = -1e9, lastW = null, lastX = pet.x, ms = 0, stopAt = null;
                let toggles = 0, stopStart = 0, flipBack = 0, kicks = 0, lingered = 0, atBall = 0;
                while (pet.act && ms < 20000) {
                  const dt = frame[step](); pet.update(dt); ms += dt; const a = pet.act; if (!a) break;
                  if (a.kicks !== kicks) { lingered = Math.max(lingered, atBall); atBall = 0; }
                  kicks = a.kicks;
                  const walking = a.phase === 'chase' && Math.abs(pet.x - lastX) > .01;
                  // Standing with a slow ball on the ground at its foot.
                  const B = a.ball, b = pet.bb(), foot = pet.facing > 0 ? pet.x + b.r + 1 + B.r : pet.x + b.l - 1 - B.r;
                  if (a.phase === 'chase' && !walking && a.kicks < 3 && B.vy === 0 && Math.abs(B.vx) < 10 && Math.abs(B.x - foot) <= 3) atBall += dt;
                  if (pet.facing !== lastF) { if (ms - lastFlip < 200) flipBack++; lastFlip = ms; }
                  if (lastW !== null && walking !== lastW) {
                    toggles++;
                    if (walking && stopAt !== null && ms - stopAt < 150) stopStart++;
                    if (!walking) stopAt = ms;
                  }
                  if (a.phase !== 'chase') stopAt = null;
                  lastF = pet.facing; lastW = walking; lastX = pet.x;
                }
                worst.games++;
                if (pet.act) worst.unfinished++;
                worst.stopStart = Math.max(worst.stopStart, stopStart); worst.flipBack = Math.max(worst.flipBack, flipBack);
                worst.extra = Math.max(worst.extra, toggles - 2 * (kicks + 1)); worst.kicks = Math.min(worst.kicks, kicks);
                worst.lingered = Math.max(worst.lingered, lingered);
              }
              return JSON.stringify(worst);
            })()
            """)
            XCTAssertEqual(r["games"] as? Int, 120)
            XCTAssertEqual(r["unfinished"] as? Int, 0, "every game ends")
            XCTAssertEqual(r["kicks"] as? Int, 3, "three kicks in every game")
            XCTAssertEqual(r["stopStart"] as? Int, 0, "stopped and set off again within 0.15 s")
            XCTAssertEqual(r["flipBack"] as? Int, 0, "turned and turned back within 0.2 s")
            XCTAssertLessThanOrEqual(r["extra"] as? Int ?? 99, 2, "more than one run and stop per kick")
            XCTAssertLessThanOrEqual(r["lingered"] as? Double ?? 9999, 300, "stood at a ball by its foot before kicking (ms)")
        }
    }

    func testTooMuchAndItSaysSoInstead() async throws {
        try await scene { scene in
            let r = try await json(scene, """
            (() => {
              app.cmd({type: 'treat', full: true, text: '배불러…'});
              const fed = !!pet.chip, said1 = pet.callout && pet.callout.text;
              pet.enter('idle', {dur: 99999}); pet.callout = null;
              app.cmd({type: 'toss', tired: true, text: '헥헥… 좀 쉴래'});
              return JSON.stringify({fed, said1, played: !!pet.act, said2: pet.callout && pet.callout.text});
            })()
            """)
            XCTAssertEqual(r["fed"] as? Bool, false)
            XCTAssertEqual(r["said1"] as? String, "배불러…")
            XCTAssertEqual(r["played"] as? Bool, false)
            XCTAssertEqual(r["said2"] as? String, "헥헥… 좀 쉴래")
        }
    }
}
