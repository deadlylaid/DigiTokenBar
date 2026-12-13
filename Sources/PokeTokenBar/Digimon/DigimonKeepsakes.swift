import SwiftUI

/// A keepsake a regular visitor left (step 34, after Neko Atsume's mementos): on its third and fifth visit.
/// Only to keep and look at: nothing spends it.
struct DigimonKeepsake: Codable, Sendable, Equatable {
    /// `Kind` raw value (a kind from a newer version is kept and shown as a plain gift).
    var kind: String
    /// The visitor's species key, which visit it was, and the day.
    var from: String
    var visit: Int
    var day: String

    enum Kind: String, CaseIterable, Sendable {
        case leaf, star, bell, key, moon, drop, flame, snowflake, sun, cloud, note, sparkles

        /// The same Digimon leaves the same thing on the same visit, on every Mac.
        static func of(_ species: String, visit: Int) -> Kind {
            allCases[Int(DigimonBattle.fnv1a("keepsake|\(species)|\(visit)") % UInt64(allCases.count))]
        }

        var symbol: String {
            switch self {
            case .leaf: return "leaf.fill"
            case .star: return "star.fill"
            case .bell: return "bell.fill"
            case .key: return "key.fill"
            case .moon: return "moon.fill"
            case .drop: return "drop.fill"
            case .flame: return "flame.fill"
            case .snowflake: return "snowflake"
            case .sun: return "sun.max.fill"
            case .cloud: return "cloud.fill"
            case .note: return "music.note"
            case .sparkles: return "sparkles"
            }
        }

        var color: Color {
            switch self {
            case .leaf: return Color(red: 0.35, green: 0.68, blue: 0.33)
            case .star, .sun: return Color(red: 0.95, green: 0.72, blue: 0.15)
            case .bell: return Color(red: 0.85, green: 0.6, blue: 0.2)
            case .key: return Color(red: 0.6, green: 0.55, blue: 0.45)
            case .moon: return Color(red: 0.55, green: 0.5, blue: 0.85)
            case .drop: return Color(red: 0.3, green: 0.6, blue: 0.95)
            case .flame: return Color(red: 0.93, green: 0.4, blue: 0.25)
            case .snowflake: return Color(red: 0.45, green: 0.75, blue: 0.95)
            case .cloud: return Color(red: 0.6, green: 0.65, blue: 0.75)
            case .note: return Color(red: 0.85, green: 0.4, blue: 0.65)
            case .sparkles: return Color(red: 0.75, green: 0.5, blue: 0.95)
            }
        }
    }

    var known: Kind? { Kind(rawValue: kind) }
}

extension DigimonText {
    func keepsakeName(_ kind: DigimonKeepsake.Kind?) -> String {
        guard let kind else { return ko ? "작은 선물" : "A little gift" }
        switch kind {
        case .leaf: return ko ? "네잎 나뭇잎" : "Four-leaf leaf"
        case .star: return ko ? "별 조각" : "Star shard"
        case .bell: return ko ? "작은 종" : "Little bell"
        case .key: return ko ? "낡은 열쇠" : "Old key"
        case .moon: return ko ? "초승달 돌" : "Crescent stone"
        case .drop: return ko ? "물방울 구슬" : "Dewdrop bead"
        case .flame: return ko ? "따뜻한 불씨" : "Warm ember"
        case .snowflake: return ko ? "녹지 않는 눈꽃" : "Unmelting snowflake"
        case .sun: return ko ? "햇살 조각" : "Sunbeam shard"
        case .cloud: return ko ? "구름 솜" : "Cloud fluff"
        case .note: return ko ? "노래 음표" : "Song note"
        case .sparkles: return ko ? "반짝이 가루" : "Sparkle dust"
        }
    }

    /// What a visitor says on arrival (step 34): the first time, again, often, a regular.
    func visitorGreeting(_ name: String, firstSeen: Bool, visit: Int) -> String {
        if firstSeen || visit <= 1 { return visitorGreeting(name, firstSeen: firstSeen) }
        switch visit {
        case 2: return ko ? "\(name) 또 왔다!" : "\(name) is back!"
        case 3, 4: return ko ? "\(name) 자주 오네!" : "\(name) again!"
        default: return ko ? "단골 \(name)!" : "Our regular, \(name)!"
        }
    }

    /// The pet's word when a regular leaves its keepsake.
    func keepsakeCallout(_ kind: DigimonKeepsake.Kind?) -> String {
        let name = keepsakeName(kind)
        guard ko else { return "It left a \(name.lowercased())!" }
        return "\(name)\(Self.hasFinalConsonant(name) ? "을" : "를") 두고 갔어!"
    }

    var friendshipTitle: String { ko ? "단골" : "Regular" }
    func friendshipHelp(_ visits: Int) -> String { ko ? "\(visits)번 놀러 왔어요" : "Came by \(visits) times" }
    var keepsakesTitle: String { ko ? "기념품" : "Keepsakes" }
    func keepsakeHelp(_ name: String, from: String, visit: Int) -> String {
        ko ? "\(from)\(Self.hasFinalConsonant(from) ? "이" : "가") \(visit)번째 방문에 두고 간 \(name)"
           : "\(name), left by \(from) on visit \(visit)"
    }
    var keepsakesHint: String {
        ko ? "같은 손님이 세 번째와 다섯 번째로 올 때 기념품을 두고 가요." : "A visitor leaves a keepsake on its third and fifth visit."
    }

    // Crowned visitors (step 37).
    func crownedGreeting(_ name: String, _ size: VisitorSize) -> String {
        switch size {
        case .giant: return ko ? "엄청 큰 \(name)\(Self.hasFinalConsonant(name) ? "이다" : "다")!" : "A huge \(name)!"
        case .tiny: return ko ? "조그만 \(name)\(Self.hasFinalConsonant(name) ? "이다" : "다")!" : "A tiny \(name)!"
        }
    }
    func crownHelp(_ size: VisitorSize) -> String {
        switch size {
        case .giant: return ko ? "엄청 큰 개체를 만났어요 (금 왕관)" : "Met a huge one (gold crown)"
        case .tiny: return ko ? "아주 작은 개체를 만났어요 (은 왕관)" : "Met a tiny one (silver crown)"
        }
    }
}

/// A gold (huge) or silver (tiny) crown (step 37).
@MainActor
struct CrownIcon: View {
    let size: VisitorSize
    var point: CGFloat = 10

    var body: some View {
        Image(systemName: "crown.fill")
            .font(.system(size: point, weight: .semibold))
            .foregroundStyle(size == .giant ? Color(red: 0.9, green: 0.68, blue: 0.12) : Color(red: 0.62, green: 0.66, blue: 0.72))
    }
}
