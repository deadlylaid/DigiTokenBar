import Foundation

// Surprise from the user's touch (step 28, docs/digimon/step28-touch-surprise.md; user's rules, 2026-12-02):
// - A stroke on the desktop pet surprises it one time in ten (instead of hearts); the first surprise of the
//   day gives a surprise point, the later ones none.
// - A treat or a ball (within the hand-care limit) surprises it three times in ten; together they give at
//   most three points a day.
// - Which touch surprises is set by the player's number, the day and the touch's count, so restarting or
//   restoring a backup gives the same, like the day's luck (step 12). An egg is not surprised.

enum TouchKind: String, Sendable {
    /// A stroke on the desktop pet.
    case pat
    /// A treat or a ball (hand care, step 25).
    case care
}

enum TouchRules {
    /// Percent of touches that surprise it.
    static let patChance: UInt64 = 10
    static let careChance: UInt64 = 30
    /// Points a day.
    static let patPointsPerDay = 1
    static let carePointsPerDay = 3
}

struct TouchResult: Equatable, Sendable {
    var surprised = false
    /// Surprise points it gave: 0 or 1.
    var points = 0
}

extension EvolutionEngine {
    /// Counts a touch and tells whether it surprised the Digimon and gave a point.
    func touchSurprise(_ state: inout DigimonState, _ kind: TouchKind, at now: Date) -> TouchResult {
        guard state.partner.speciesKey != nil else { return TouchResult() }
        let player = ensurePlayerID(&state)
        let day = dayKey(now)
        var book = state.luck ?? LuckBook()
        if book.touchDay != day {
            book.touchDay = day
            book.pats = 0; book.cares = 0; book.patPoints = 0; book.carePoints = 0
        }
        let n: Int, chance: UInt64
        switch kind {
        case .pat: book.pats += 1; n = book.pats; chance = TouchRules.patChance
        case .care: book.cares += 1; n = book.cares; chance = TouchRules.careChance
        }
        // Care this stage (step 31): every treat or ball, and the day's first stroke.
        if kind == .care || n == 1 { state.partner.stageSignals.care += 1 }
        var result = TouchResult()
        result.surprised = DigimonBattle.fnv1a("touch|\(player)|\(day)|\(kind.rawValue)|\(n)") % 100 < chance
        if result.surprised {
            switch kind {
            case .pat where book.patPoints < TouchRules.patPointsPerDay:
                book.patPoints += 1; result.points = 1
            case .care where book.carePoints < TouchRules.carePointsPerDay:
                book.carePoints += 1; result.points = 1
            default: break
            }
            book.surprise += result.points
        }
        state.luck = book
        return result
    }
}

extension DigimonText {
    var surprisedSay: String { ko ? "앗!" : "Oh!" }
    var surprisedPointSay: String { ko ? "앗! 놀람 +1" : "Oh! Surprise +1" }
    func surprisedText(_ result: TouchResult) -> String { result.points > 0 ? surprisedPointSay : surprisedSay }
}
