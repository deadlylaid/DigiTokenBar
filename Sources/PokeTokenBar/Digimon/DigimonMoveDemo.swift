import SwiftUI
import WebKit

/// Move names by species, read once from the scene's move table (`DigimonMovesData`), for the dex.
enum DigimonMoves {
    static let names: [String: (ko: String, en: String)] = {
        var out: [String: (ko: String, en: String)] = [:]
        let text = "\n" + DigimonMovesData.js
        let unescape = { (s: Substring) in String(s).replacingOccurrences(of: "\\'", with: "'").replacingOccurrences(of: "\\\\", with: "\\") }
        for m in text.matches(of: /\n  (\w+): \{ko: '((?:[^'\\]|\\.)*)', en: '((?:[^'\\]|\\.)*)'/) {
            out[String(m.output.1)] = (unescape(m.output.2), unescape(m.output.3))
        }
        return out
    }()

    static func name(_ key: String, language: AppLanguage) -> String? {
        guard let n = names[key] else { return nil }
        return language == .ko ? n.ko : n.en
    }
}

/// The dex's move demo (step 24): a small scene of its own, not one of the hub's, where the chosen Digimon
/// attacks a training target again and again with its move, so the move can be seen without raising it.
@MainActor
struct DigimonMoveDemoView: NSViewRepresentable {
    let hub: DigimonSceneHub
    let key: String
    let stage: Int
    let line: String
    let lineColor: String?
    let language: AppLanguage

    final class Coordinator {
        var scene: DigimonScene?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let scene = DigimonScene(mode: .popover)
        context.coordinator.scene = scene
        let (key, stage, line, lineColor, ko) = (key, stage, line, lineColor, language == .ko)
        Task { @MainActor in
            if let data = await hub.image(for: key) {
                scene.sprite(key: key, dataURI: "data:image/png;base64," + data.base64EncodedString())
            }
            scene.apply(["key": key, "line": line, "lineColor": lineColor ?? NSNull(), "stage": stage, "sleeping": false,
                         "lang": ko ? "ko" : "en", "still": true])
            scene.command(["type": "demo"])
        }
        return scene.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

extension DigimonText {
    func dexMove(_ name: String) -> String { ko ? "필살기: \(name)" : "Move: \(name)" }
    var dexSeeMove: String { ko ? "기술 보기" : "See the move" }
    var dexHideMove: String { ko ? "닫기" : "Close" }
    var dexSeeMoveHelp: String {
        ko ? "이 디지몬이 연습 상대에게 필살기를 쓰는 모습을 보여 줘요." : "Shows this Digimon using its move on a training target."
    }
}
