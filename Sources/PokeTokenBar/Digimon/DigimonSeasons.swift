import Foundation

// Step 33: the story of while you were away, a winter festival and a scene that grows with the dex.
// Pure rules here; the hub sends them to the scenes, which draw them.

/// The winter festival (step 33): December and New Year's Day. Snow and a little tree in the scene; on
/// Christmas Eve and Day a hat; on Christmas Day and New Year's Day a special visitor and a greeting.
enum DigimonHoliday: String, Equatable {
    case christmas, newYear
}

enum DigimonSeason {
    /// UserDefaults key for the Settings switch "Seasonal decorations" (on unless turned off).
    static let decorationsKey = "digimonSeasonal"

    /// Snow and the tree: all of December and New Year's Day.
    static func isWinterFestival(_ date: Date, calendar: Calendar = .current) -> Bool {
        let d = calendar.dateComponents([.month, .day], from: date)
        return d.month == 12 || (d.month == 1 && d.day == 1)
    }

    /// Christmas Eve and Day, New Year's Day.
    static func holiday(_ date: Date, calendar: Calendar = .current) -> DigimonHoliday? {
        let d = calendar.dateComponents([.month, .day], from: date)
        if d.month == 12, d.day == 24 || d.day == 25 { return .christmas }
        if d.month == 1, d.day == 1 { return .newYear }
        return nil
    }

    /// The days a special visitor comes: Christmas Day and New Year's Day (not the Eve).
    static func bringsVisitor(_ date: Date, calendar: Calendar = .current) -> Bool {
        let d = calendar.dateComponents([.month, .day], from: date)
        return (d.month == 12 && d.day == 25) || (d.month == 1 && d.day == 1)
    }
}

/// The scene's ground grows with the dex (step 33, after Cookie Clicker's milk and Terraria's bestiary):
/// grass, then flowers, pebbles, a bush and butterflies; and each completed line plants a flower in its
/// egg color. No number on screen.
enum DigimonGarden {
    /// Species raised for each level of the ground.
    static let thresholds = [10, 25, 50, 100, 200]
    /// At most this many badge flowers (the ground is narrow).
    static let maxFlowers = 12

    static func level(raised: Int) -> Int { thresholds.filter { raised >= $0 }.count }

    /// The egg colors of the completed lines, in line order.
    static func flowers(lines: [DigimonLine], dex: Set<String>) -> [String] {
        Array(lines.filter { DigimonDex.lineProgress($0, dex: dex).complete }.map(\.eggColorHex).prefix(maxFlowers))
    }
}

/// What happened while the popover was closed (step 33, after the idle games' "while you were away"):
/// the Digimon tells it when the popover opens after `minimumAway`. Kept per Mac (UserDefaults, not the
/// save), so an update or a restart carries it on and the time the app was off counts as time away.
struct DigimonAwayLog: Codable, Equatable {
    /// UserDefaults key of the log while the popover is closed.
    static let defaultsKey = "digimonAwayLog"

    static let minimumAway: TimeInterval = 3600
    /// At most this many things told (each a short line), after the greeting.
    static let maxTold = 3

    let since: Date
    var bugs = 0
    var visitors: [String] = []
    var hatched = false
    var evolvedTo: String?
    var graduated: String?
    var fragments = 0

    init(since: Date) { self.since = since }

    mutating func record(_ events: [DigimonEvent]) {
        for event in events {
            switch event {
            case .hatched: hatched = true
            case .evolved(_, let to), .jogressed(_, _, let to), .armorEvolved(_, let to, _): evolvedTo = to
            case .graduated(_, let path): graduated = path.last; evolvedTo = nil; hatched = false
            case .visited(let species, _, _): if !visitors.contains(species) { visitors.append(species) }
            case .fragmentFound, .digimentalMade, .goldenDigimental: fragments += 1
            default: break
            }
        }
    }

    /// The lines to say, nil when the popover was closed for less than `minimumAway`. Something always comes
    /// back after a long time away: a greeting even when nothing happened.
    func story(now: Date, holiday: DigimonHoliday?, text t: DigimonText, name: (String) -> String) -> [String]? {
        guard now.timeIntervalSince(since) >= Self.minimumAway else { return nil }
        var told: [String] = []
        if let graduated { told.append(t.awayGraduated(name(graduated))) }
        if hatched { told.append(t.awayHatched) }
        if let evolvedTo { told.append(t.awayEvolved(name(evolvedTo))) }
        if !visitors.isEmpty { told.append(t.awayVisitors(visitors.map(name))) }
        if bugs > 0 { told.append(t.awayBugs(bugs)) }
        if fragments > 0 { told.append(t.awayFragments) }
        let greeting = holiday.map(t.holidayGreeting) ?? (told.isEmpty ? t.awayMissedYou : t.awayWelcome)
        return [greeting] + told.prefix(Self.maxTold)
    }
}

extension DigimonText {
    /// 이/가, 은/는, (으)로 ...: the particle after a Korean word, by whether it ends in a final consonant.
    nonisolated static func hasFinalConsonant(_ word: String) -> Bool {
        guard let last = word.unicodeScalars.last, (0xAC00...0xD7A3).contains(last.value) else { return false }
        return (last.value - 0xAC00) % 28 != 0
    }

    var awayWelcome: String { ko ? "왔구나! 기다렸어!" : "You're back! I missed you!" }
    var awayMissedYou: String { ko ? "보고 싶었어!" : "I missed you!" }
    func awayGraduated(_ name: String) -> String { ko ? "\(name) 졸업식을 했어!" : "\(name) graduated!" }
    var awayHatched: String { ko ? "알에서 깨어났어!" : "I hatched!" }
    func awayEvolved(_ name: String) -> String {
        guard ko else { return "I evolved into \(name)!" }
        let lastIsRieul = name.unicodeScalars.last.map { (0xAC00...0xD7A3).contains($0.value) && ($0.value - 0xAC00) % 28 == 8 } ?? false
        return "\(name)\(Self.hasFinalConsonant(name) && !lastIsRieul ? "으로" : "로") 진화했어!"
    }
    func awayVisitors(_ names: [String]) -> String {
        guard ko else {
            if names.count == 1 { return "\(names[0]) came to visit." }
            if names.count == 2 { return "\(names[0]) and \(names[1]) came to visit." }
            return "\(names.count) visitors came by!"
        }
        let subject = { (w: String) in w + (Self.hasFinalConsonant(w) ? "이" : "가") }
        if names.count == 1 { return "\(subject(names[0])) 놀러 왔었어." }
        if names.count == 2 { return "\(names[0])\(Self.hasFinalConsonant(names[0]) ? "이랑" : "랑") \(subject(names[1])) 놀러 왔었어." }
        return "손님이 \(names.count)마리나 왔었어!"
    }
    func awayBugs(_ n: Int) -> String {
        ko ? "버그를 \(n)마리 잡았어!" : (n == 1 ? "I caught a bug!" : "I caught \(n) bugs!")
    }
    var awayFragments: String { ko ? "디지멘탈 조각도 찾았어!" : "I found a Digimental fragment too!" }
    func holidayGreeting(_ holiday: DigimonHoliday) -> String {
        switch holiday {
        case .christmas: return ko ? "메리 크리스마스!" : "Merry Christmas!"
        case .newYear: return ko ? "새해 복 많이 받아!" : "Happy New Year!"
        }
    }
    var seasonalTitle: String { ko ? "계절 장식" : "Seasonal decorations" }
    var seasonalHelp: String {
        ko ? "12월에는 장면에 눈이 내리고 작은 트리가 서요. 크리스마스와 새해 첫날에는 특별한 손님이 와요(손님은 끄지 않아요)."
           : "In December snow falls in the scene and a little tree stands. A special visitor comes on Christmas Day and New Year's Day (the visitor stays even when off)."
    }
}
