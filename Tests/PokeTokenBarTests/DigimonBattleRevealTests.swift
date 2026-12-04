import AppKit
import WebKit
import XCTest
@testable import PokeTokenBar

/// A battle is decided before the scene plays it; the home kept showing the result at once, which gave the
/// ending away. Now the home waits for the scene's last round (`battleDone`), and gives up waiting when the
/// battle cannot play or no scene plays it.
@MainActor
final class DigimonBattleRevealTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("battle-reveal-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func hub(online: Bool) throws -> DigimonSceneHub {
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "5496E6"))
        let sprites = DigimonSpriteStore(directory: dir.appendingPathComponent("sprites"), fetch: { request in
            guard online else { throw URLError(.notConnectedToInternet) }
            return (png, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        var s = DigimonState.newEgg(lineID: "agumon")
        s.partner.speciesKey = "agumon"; s.partner.level = .child; s.partner.path = ["agumon"]
        let url = dir.appendingPathComponent("s.json")
        try JSONEncoder().encode(DigimonStore.Saved(digimon: s)).write(to: url)
        return DigimonSceneHub(digimon: DigimonStore(fileURL: url, clock: { Date() }), sprites: sprites)
    }

    private let result = BattleResult(won: true, rounds: [BattleRound(attacker: .me, hit: true)])

    /// The scene says when the last round played; the home shows the result then.
    func testTheSceneTellsTheAppWhenTheBattleIsOver() async throws {
        let scene = DigimonScene(mode: .popover)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 360, height: 168), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scene.webView.frame = NSRect(x: 0, y: 0, width: 360, height: 168)
        window.contentView = scene.webView
        window.orderFront(nil)
        defer { window.close() }
        var done = 0
        scene.onBattleDone = { done += 1 }
        let png = try XCTUnwrap(DigimonEggArt.png(size: 64, hex: "F28C3E"))
        for key in ["agumon", "gabumon"] { scene.sprite(key: key, dataURI: "data:image/png;base64," + png.base64EncodedString()) }
        scene.apply(["key": "agumon", "line": "agumon", "stage": 3, "sleeping": false, "lang": "ko"])
        var ready = false
        for _ in 0..<100 where !ready {
            try await Task.sleep(for: .milliseconds(100))
            ready = (try? await scene.webView.evaluateJavaScript("typeof pet !== 'undefined' && !!pet")) as? Bool ?? false
        }
        XCTAssertTrue(ready)
        _ = try await scene.webView.evaluateJavaScript("""
        (() => { pet.bug = null; pet.bugIn = 1e9;
          app.cmd({type: 'battle', foe: 'gabumon', foeStage: 3, won: true, rounds: [{a: 'me', hit: true}, {a: 'foe', hit: false}]});
          return true; })()
        """)
        let midway = try await scene.webView.evaluateJavaScript("for (let i = 0; i < 20; i++) pet.update(30); !!pet.fight") as? Bool
        XCTAssertEqual(midway, true, "still fighting")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(done, 0, "not over before the last round")
        _ = try await scene.webView.evaluateJavaScript("for (let i = 0; i < 1200 && !(pet.fight && pet.fight.done); i++) pet.update(30); true")
        for _ in 0..<20 where done == 0 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(done, 1)
    }

    func testTheHomeWaitsForTheLastRound() async throws {
        let hub = try hub(online: true)
        let scene = DigimonScene(mode: .popover)
        hub.register(scene)
        hub.playBattle(foe: "gabumon", result: result)
        XCTAssertTrue(hub.battleInPlay, "playing: the result waits")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(hub.battleInPlay, "the scene has not said it is over")
        scene.onBattleDone()
        XCTAssertFalse(hub.battleInPlay, "over: the result shows")
    }

    func testABattleThatCannotPlayDoesNotHoldTheResult() async throws {
        let hub = try hub(online: false)   // the foe's sprite cannot be fetched
        hub.register(DigimonScene(mode: .popover))
        hub.playBattle(foe: "gabumon", result: result)
        for _ in 0..<40 where hub.battleInPlay { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(hub.battleInPlay)
    }

    func testWithNoSceneOverTheResultShowsAfterAWhile() async throws {
        let hub = try hub(online: true)
        hub.battleRevealAfter = .milliseconds(300)
        let scene = DigimonScene(mode: .popover)   // registered, but never plays (no frames)
        hub.register(scene)
        hub.playBattle(foe: "gabumon", result: result)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(hub.battleInPlay)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertFalse(hub.battleInPlay, "given up waiting")
        _ = scene
    }
}
