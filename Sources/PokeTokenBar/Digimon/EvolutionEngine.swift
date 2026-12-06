import Foundation

/// Growth numbers. Defaults follow docs/digimon/step2-engine-design.md.
struct GrowthRules: Sendable, Equatable {
    /// 200,000 tokens = 1 experience point. Every token counts: there is no daily cap (it was 150 until
    /// 2026-11-25, issue #4). The thresholds and `speed` set the pace instead.
    var tokensPerExp = 200_000
    /// Growth speed picked in Settings (`DigimonStore.growthSpeeds`): 2 means each stage needs half.
    var speed = 1.0
    /// The "fast growth (testing)" switch: 0.1 means a tenth of the experience, on top of `speed`.
    var growthMultiplier = 1.0
    /// Local hours counted as "night".
    var nightHours = 0..<6
    /// Auto-pick the top candidate when the user has not chosen within this time.
    var choiceTimeout: TimeInterval = 24 * 60 * 60
    var maxChoices = 3
    /// False (the default, like a V-Pet): with several candidates the Digimon evolves straight into
    /// the best match for how it was raised. True brings back the choice cards.
    var userPicksEvolution = false
    /// How many lines a new egg offers (drawn at random, lines never raised first).
    var eggOfferSize = 3
    /// The card's requirements decide which routes are open (`growthOptions`). Off = every allowed
    /// route, picked by tendency only.
    var cardConditions = true
    /// Average hours of coding per coding day that meets the hardest Vital Values route of a Digimon.
    /// Set from the user's own logs (2026-11: median 4 h, best days 6 h).
    var vitalHoursPerDay = 6.0
    /// The card's battle and win-ratio requirements count (battle mode).
    var battleConditions = true
    /// Weighted battles in a stage that meet the hardest battle route.
    var battlesPerStage = 10.0
    /// Practice battles against wild Digimon per day.
    var practiceBattlesPerDay = 5
    /// A battle with another user's code counts as this many.
    var codeBattleWeight = 3
    /// The card's win-ratio requirement counts up to this percent (the user's call, 2026-11-14). Cards
    /// ask up to 70%, but practice against wild Digimon of the same level is won about 41% untrained to
    /// 68% fully trained, so 70% was out of reach on average.
    var maxWinRatio = 50
    /// Trophies per day of the stage that meet the hardest trophy route. A day with one tool gives at
    /// most 2 (coding, no full limit), so coding every day within limits is enough; a day with two
    /// tools gives 3 and makes up for a missed day.
    var trophiesPerDay = 2.0
    /// How long a full stage that can merge waits for a friend's code before it grows as usual.
    var jogressWait: TimeInterval = 24 * 60 * 60
    /// How long a full stage that can armor-evolve with an owned Digimental waits for the user.
    var armorWait: TimeInterval = 24 * 60 * 60

    static let standard = GrowthRules()

    /// Experience needed to leave each stage at 1× (ultimate = graduation): 10,200 from egg to
    /// graduation. Ten times the numbers before 2026-11-25, when the daily cap went away.
    static let baseThresholds: [DigimonLevel: Int] = [
        .digitama: 200, .babyI: 400, .babyII: 600, .child: 1200, .adult: 2000, .perfect: 2800, .ultimate: 3000,
    ]
    /// The unit saves keep their experience in (`DigimonState.expScale`). Saves from before the ×10
    /// thresholds have none and are scaled on load (`DigimonSaveIO.sanitized`).
    static let expScale = 10

    func threshold(for level: DigimonLevel) -> Int {
        let base = Double(Self.baseThresholds[level] ?? 1000)
        // The small epsilon keeps a value like 200 × 0.1 = 20.000000000000004 at 20.
        let needed = base / max(speed, 0.01) * growthMultiplier
        return max(1, Int((needed - 1e-9).rounded(.up)))
    }

    /// Experience for a whole life, egg to graduation: more than this never means anything.
    var lifeThreshold: Int { DigimonLevel.allCases.reduce(0) { $0 + threshold(for: $1) } }
}

/// Evolution *conditions*, kept apart from the evolution data in `DigimonCatalog`.
struct EvolutionRules: Sendable {
    enum HiddenCondition: Sendable, Equatable {
        /// Limits filled while at the current stage (care mistakes).
        case limitHits(atLeast: Int)
        /// Bugs defeated while at the current stage.
        case bugsDefeated(atLeast: Int)
    }

    /// Special evolutions that only appear as candidates once their condition is met.
    var hidden: [String: HiddenCondition]
    /// Never offered by normal growth (e.g. Jogress results, added after the MVP).
    var locked: Set<String>
    /// Single evolutions ("from>to") growth never takes, on every line. The card data adds its own
    /// Jogress steps per line (`DigimonLine.mergeSteps`); see `isLocked`.
    var lockedEdges: Set<String> = []
    /// Named Jogress across cards (the device's War Greymon + Metal Garurumon = Omegamon). The app has
    /// no backup slot, so the partner counts once it is in the dex (raised before). It takes the place
    /// of graduation when the stage is full.
    var specialJogress: [SpecialJogress] = []
    /// Merges come from a friend's code (`EvolutionEngine.jogress`): a full stage with a Jogress route
    /// waits for one. Off = the card's merges are never taken and a named Jogress happens by itself
    /// once its partner was raised before.
    var friendJogress = true

    struct SpecialJogress: Sendable, Equatable, Hashable {
        let from: String
        let partner: String
        let to: String
    }

    static let mvp = EvolutionRules(
        hidden: [
            "blitzgreymon": .bugsDefeated(atLeast: 20),
            "cresgarurumon": .bugsDefeated(atLeast: 20),
            "donedevimon": .limitHits(atLeast: 3),
            "nidhoggmon": .limitHits(atLeast: 3),
        ],
        // A named Jogress result is reached only by that merge, never by growth.
        locked: Set(DigimonCatalogData.specialJogress.map(\.to)),
        specialJogress: DigimonCatalogData.specialJogress)

    /// The special Jogress this Digimon can do now, if any.
    func specialJogress(for state: DigimonState, in catalog: DigimonCatalog) -> SpecialJogress? {
        guard let current = state.partner.speciesKey,
              let line = catalog.lines[state.partner.lineID] else { return nil }
        return specialJogress.first {
            $0.from == current && state.dex.contains($0.partner) && line.members.contains($0.to)
                && catalog.species($0.to) != nil
        }
    }

    /// A step growth never takes on this line: a Jogress on its card, a step into an Armor Digimon
    /// (it needs a Digimental), or locked everywhere.
    func isLocked(_ from: String, _ to: String, in line: DigimonLine) -> Bool {
        let step = "\(from)>\(to)"
        return lockedEdges.contains(step) || line.mergeSteps.contains(step) || line.digimentalSteps[step] != nil
    }

    func isMet(_ condition: HiddenCondition, by signals: GrowthSignals) -> Bool {
        switch condition {
        case .limitHits(let n): signals.limitHits >= n
        case .bugsDefeated(let n): signals.bugsDefeated >= n
        }
    }
}

/// Pure growth logic: no UI, no clock, no disk. Every input carries its own date.
struct EvolutionEngine: Sendable {
    let catalog: DigimonCatalog
    let rules: EvolutionRules
    let growth: GrowthRules
    let calendar: Calendar

    init(catalog: DigimonCatalog = .mvp, rules: EvolutionRules = .mvp,
         growth: GrowthRules = .standard, calendar: Calendar = .current) {
        self.catalog = catalog
        self.rules = rules
        self.growth = growth
        self.calendar = calendar
    }

    // MARK: Inputs

    /// New tokens from one provider. Returns what happened (hatch, evolution, choice, graduation).
    @discardableResult
    func addUsage(_ state: inout DigimonState, tokens: Int, provider: String, at date: Date) -> [DigimonEvent] {
        guard tokens > 0 else { return [] }
        let day = dayKey(date)
        if state.expDay != day {
            state.expDay = day
            state.expToday = 0
        }
        let hour = calendar.component(.hour, from: date)
        let isNight = growth.nightHours.contains(hour)
        state.partner.stageSignals.activeHours.insert(String(format: "%@ %02d", day, hour))
        state.partner.stageSignals.toolsByDay[day, default: []].insert(provider)
        for keyPath in [\DigimonState.partner.stageSignals, \DigimonState.lifetimeSignals] {
            state[keyPath: keyPath].tokens += tokens
            if isNight { state[keyPath: keyPath].nightTokens += tokens }
            state[keyPath: keyPath].tokensByProvider[provider, default: 0] += tokens
            state[keyPath: keyPath].activeDays.insert(day)
        }

        // Every token counts, however many there are in a day; what is not yet a whole point carries.
        let total = state.tokenRemainder + tokens
        let earned = total / growth.tokensPerExp
        state.tokenRemainder = total % growth.tokensPerExp
        state.expToday += earned   // shown on the home as today's experience
        state.partner.stageExp += earned
        if state.pendingChoice != nil {
            // Waiting for the user's pick: keep the bar full, don't overflow.
            state.partner.stageExp = min(state.partner.stageExp, growth.threshold(for: state.partner.level))
        }
        if state.jogressWait?.over == false || state.armorWait?.over == false {
            // Waiting for a friend or a Digimental: experience keeps counting and carries into the next
            // stage, less than a stage's worth so the next stage never fills at once (thresholds only grow).
            state.partner.stageExp = min(state.partner.stageExp, 2 * growth.threshold(for: state.partner.level) - 1)
        }
        return advance(&state, at: date)
    }

    func recordLimitHit(_ state: inout DigimonState, at date: Date? = nil) {
        state.partner.stageSignals.limitHits += 1
        state.lifetimeSignals.limitHits += 1
        if let date { state.partner.stageSignals.limitDays.insert(dayKey(date)) }
    }

    func recordBugDefeated(_ state: inout DigimonState) {
        state.partner.stageSignals.bugsDefeated += 1
        state.lifetimeSignals.bugsDefeated += 1
    }

    /// The user picks one of the offered candidates.
    @discardableResult
    func choose(_ state: inout DigimonState, _ key: String, at date: Date) -> [DigimonEvent] {
        guard let pending = state.pendingChoice, pending.candidates.contains(key) else { return [] }
        state.pendingChoice = nil
        var events = evolve(&state, to: key, at: date)
        events += advance(&state, at: date)
        return events
    }

    /// Re-checks thresholds after the growth rules change (e.g. fast growth turned on): a stage that
    /// is now full evolves or offers its choice right away.
    @discardableResult
    func settle(_ state: inout DigimonState, at date: Date) -> [DigimonEvent] {
        advance(&state, at: date)
    }

    /// Call periodically: after `choiceTimeout`, picks the top evolution candidate, or the egg line.
    @discardableResult
    func tick(_ state: inout DigimonState, now: Date) -> [DigimonEvent] {
        if let offered = state.eggChoiceOfferedAt, now.timeIntervalSince(offered) >= growth.choiceTimeout {
            return chooseEggLine(&state, autoEggLine(for: state), at: now)
        }
        if let wait = state.jogressWait, !wait.over, now.timeIntervalSince(wait.openedAt) >= growth.jogressWait {
            return advance(&state, at: now)   // no friend's code came: grow as usual
        }
        if let wait = state.armorWait, !wait.over, now.timeIntervalSince(wait.openedAt) >= growth.armorWait {
            return advance(&state, at: now)   // no Digimental used: grow as usual (it is kept)
        }
        guard let pending = state.pendingChoice, let first = pending.candidates.first else { return [] }
        // A choice saved before choosing was turned off resolves at once.
        guard !growth.userPicksEvolution || now.timeIntervalSince(pending.offeredAt) >= growth.choiceTimeout else { return [] }
        return choose(&state, first, at: now)
    }

    /// Picks the line the egg hatches into: one of the drawn lines, a line raised before, or the
    /// line it already shows. Allowed while it is still an egg. Closes an open egg choice, so an egg
    /// that already has enough experience hatches right away.
    @discardableResult
    func chooseEggLine(_ state: inout DigimonState, _ lineID: String, at date: Date) -> [DigimonEvent] {
        guard state.partner.speciesKey == nil, eggLineChoices(for: state).contains(lineID) else { return [] }
        var events: [DigimonEvent] = []
        if state.partner.lineID != lineID {
            state.partner.lineID = lineID
            events.append(.newEgg(lineID: lineID))
        }
        state.eggChoiceOfferedAt = nil
        return events + advance(&state, at: date)
    }

    /// Every line the current egg may take. Before a draw exists (saves from before it), any line.
    func eggLineChoices(for state: DigimonState) -> Set<String> {
        guard let offer = state.eggOffer else { return Set(catalog.lines.keys) }
        return Set(offer).union(raisedLines(for: state)).union([state.partner.lineID])
            .filter { catalog.lines[$0] != nil }
    }

    /// Lines this user has raised to graduation (they can always be picked again).
    func raisedLines(for state: DigimonState) -> Set<String> {
        Set(state.graduates.map(\.lineID)).filter { catalog.lines[$0] != nil }
    }

    /// Draws the lines a new egg offers: `eggOfferSize` lines at random, lines never raised first,
    /// raised ones only to fill up. The draw is seeded by the time and the number of graduations,
    /// so it is the same every time for the same egg and is saved until the egg hatches.
    func eggOffer(for state: DigimonState, at date: Date) -> [String] {
        let raised = raisedLines(for: state)
        var rng = SeededGenerator(seed: date.timeIntervalSince1970.bitPattern &+ UInt64(state.graduates.count))
        let all = catalog.lines.keys.sorted()
        let fresh = all.filter { !raised.contains($0) }.shuffled(using: &rng)
        let again = all.filter { raised.contains($0) }.shuffled(using: &rng)
        return Array((fresh + again).prefix(growth.eggOfferSize))
    }

    /// Opens the line pick for a new egg: draws its lines and shows the first of them.
    func offerEggLines(_ state: inout DigimonState, at date: Date) {
        let offer = eggOffer(for: state, at: date)
        state.eggOffer = offer
        state.eggChoiceOfferedAt = date
        if let first = offer.first { state.partner.lineID = first }
    }

    /// When the user did not pick: among the drawn lines, the one raised least often, the line the
    /// egg already shows on a tie.
    func autoEggLine(for state: DigimonState) -> String {
        let current = state.partner.lineID
        let graduated = Dictionary(grouping: state.graduates, by: \.lineID).mapValues(\.count)
        let pool = state.eggOffer.map { Set($0) } ?? Set(catalog.lines.keys)
        return pool.filter { catalog.lines[$0] != nil }.min { a, b in
            (graduated[a, default: 0], a == current ? 0 : 1, a) < (graduated[b, default: 0], b == current ? 0 : 1, b)
        } ?? current
    }

    // MARK: Candidates

    /// Next-stage candidates for the current partner, best first, at most `maxChoices`.
    func candidates(for state: DigimonState) -> [String] {
        Array(rankedOptions(for: state).prefix(growth.maxChoices))
    }

    /// Every next form growth can take now, best first (not cut to `maxChoices`).
    func rankedOptions(for state: DigimonState) -> [String] {
        guard let line = catalog.lines[state.partner.lineID] else { return [] }
        guard let current = state.partner.speciesKey else { return [line.firstBaby] }
        let signals = state.partner.stageSignals
        let open = catalog.nextEvolutions(from: current, in: line).filter { evo in
            !rules.locked.contains(evo.to) && !rules.isLocked(current, evo.to, in: line)
        }
        let earned = open.filter { evo in rules.hidden[evo.to].map { rules.isMet($0, by: signals) } ?? true }
        // A hidden evolution that is the only way on is the device's normal route (NeoDevimon ->
        // DoneDevimon): it opens without its condition instead of ending the line early.
        let options = earned.isEmpty ? open : earned
        let ranked = options
            .map { evo in (evo, score(evo, signals: signals, baseline: state.lifetimeSignals)) }
            .sorted { lhs, rhs in lhs.1 != rhs.1 ? lhs.1 > rhs.1 : lhs.0.to < rhs.0.to }
            .map(\.0.to)
        return ranked
    }

    /// The Armor evolutions the current partner could take with a Digimental, in the line's order
    /// (step 13): one per Digimental that opens a step (Wormmon > Kongoumon comes twice, with Miracles
    /// and with Fate). Growth never takes them (`rankedOptions` leaves them out); using the Digimental is
    /// the only way. Card conditions are not checked here: the Digimental opens the step.
    func armorOptions(for state: DigimonState) -> [ArmorOption] {
        guard let current = state.partner.speciesKey, let line = catalog.lines[state.partner.lineID] else { return [] }
        return catalog.nextEvolutions(from: current, in: line).flatMap { evo -> [ArmorOption] in
            guard !rules.locked.contains(evo.to), !rules.lockedEdges.contains("\(current)>\(evo.to)") else { return [] }
            return line.digimentals(from: current, to: evo.to).map { ArmorOption(to: evo.to, digimental: $0) }
        }
    }

    // MARK: Card conditions

    /// How the stage went, as the card counts it (each 0...1).
    struct StagePerformance: Equatable {
        /// Vital Values: average hours of coding per coding day, against `vitalHoursPerDay`.
        let vital: Double
        /// Trophies per day of the stage, against `trophiesPerDay`.
        let trophies: Double
        let hoursPerDay: Double
        let trophyCount: Int
        /// Weighted battles of the stage against `battlesPerStage`, the count, and the win ratio (%).
        var battles: Double = 0
        var battleCount = 0
        var winPercent = 0
    }

    /// Trophies of the stage: each day with usage gives 1, plus 1 without a filled usage limit, plus
    /// 1 with two or more tools.
    func trophies(_ signals: GrowthSignals) -> Int {
        signals.activeDays.reduce(0) { sum, day in
            sum + 1 + (signals.limitDays.contains(day) ? 0 : 1) + ((signals.toolsByDay[day]?.count ?? 0) >= 2 ? 1 : 0)
        }
    }

    func performance(for state: DigimonState, at now: Date) -> StagePerformance {
        let s = state.partner.stageSignals
        let codingDays = max(1, s.activeDays.count)
        let hoursPerDay = Double(s.activeHours.count) / Double(codingDays)
        // Days of the stage so far, counting the ones without usage (they give no trophies).
        var stageDays = codingDays
        if let start = state.partner.stageStartedAt {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                               to: calendar.startOfDay(for: now)).day ?? 0
            stageDays = max(codingDays, days + 1)
        }
        let count = trophies(s)
        return StagePerformance(vital: min(1, hoursPerDay / growth.vitalHoursPerDay),
                                trophies: min(1, Double(count) / Double(stageDays) / growth.trophiesPerDay),
                                hoursPerDay: hoursPerDay, trophyCount: count,
                                battles: min(1, Double(s.battles) / growth.battlesPerStage), battleCount: s.battles,
                                winPercent: s.battles > 0 ? s.battleWins * 100 / s.battles : 0)
    }

    /// The forms growth may take now, best first. The card's requirements are compared only among
    /// the routes from the current Digimon: the hardest one needs a full stage (performance 1), the
    /// others their share of it. Among the met routes the tendency picks, as before. With none met,
    /// the easiest route: the card's fallback when it has one (it requires nothing), so growth never
    /// stops. The fallback is never taken while another route is met.
    func growthOptions(for state: DigimonState, at now: Date) -> [String] {
        let ranked = rankedOptions(for: state)
        // A stage that began before the app counted coding hours (no start date) evolves as before.
        guard growth.cardConditions, state.partner.stageStartedAt != nil, let current = state.partner.speciesKey,
              let line = catalog.lines[state.partner.lineID] else { return ranked }
        let battles = growth.battleConditions
        let conditions = ranked.compactMap { catalog.condition(from: current, to: $0, in: line) }
        let stat = conditions.filter { !$0.fallback && ($0.vital > 0 || $0.trophies > 0 || (battles && $0.battles > 0)) }
        guard !stat.isEmpty else { return ranked }
        let maxVital = Double(stat.map(\.vital).max() ?? 0)
        let maxTrophies = Double(stat.map(\.trophies).max() ?? 0)
        let maxBattles = battles ? Double(stat.map(\.battles).max() ?? 0) : 0
        func difficulty(_ c: DigimonStepCondition) -> Double {
            max(maxVital > 0 ? Double(c.vital) / maxVital : 0, maxTrophies > 0 ? Double(c.trophies) / maxTrophies : 0,
                maxBattles > 0 ? Double(c.battles) / maxBattles : 0, battles ? Double(c.winRatio) / 100 : 0)
        }
        let p = performance(for: state, at: now)
        var met: [String] = []
        for key in ranked {
            guard let c = catalog.condition(from: current, to: key, in: line) else { met.append(key); continue }
            if c.fallback { continue }
            let vitalOK = maxVital == 0 || p.vital + 1e-9 >= Double(c.vital) / maxVital
            let trophiesOK = maxTrophies == 0 || p.trophies + 1e-9 >= Double(c.trophies) / maxTrophies
            // Battles compare like the others; the win ratio is the card's percentage, up to `maxWinRatio`.
            let battlesOK = maxBattles == 0 || p.battles + 1e-9 >= Double(c.battles) / maxBattles
            let winOK = !battles || c.winRatio == 0 || (p.battleCount > 0 && p.winPercent >= winRatioNeeded(c))
            // A hidden evolution already earned its own condition.
            if (vitalOK && trophiesOK && battlesOK && winOK) || rules.hidden[key] != nil { met.append(key) }
        }
        if !met.isEmpty { return met }
        let easiest = ranked.min { a, b in
            let ca = catalog.condition(from: current, to: a, in: line), cb = catalog.condition(from: current, to: b, in: line)
            return (ca.map(difficulty) ?? 0) < (cb.map(difficulty) ?? 0)
        }
        return easiest.map { [$0] } ?? ranked
    }

    /// The win ratio a route needs: the card's, at most `GrowthRules.maxWinRatio`.
    func winRatioNeeded(_ condition: DigimonStepCondition) -> Int { min(condition.winRatio, growth.maxWinRatio) }

    /// How strongly the stage's usage pulls toward this candidate.
    func score(_ evo: DigimonEvolution, signals: GrowthSignals, baseline: GrowthSignals) -> Double {
        guard let target = catalog.species(evo.to) else { return 0 }
        var value = pull(target.attribute, signals: signals, baseline: baseline)
        if evo.canon { value += 0.15 }
        // An unlocked special evolution always comes first: earning it should feel like a reward.
        if rules.hidden[evo.to] != nil { value += 2 }
        return value
    }

    /// How the stage's usage pulls toward an attribute (the part of the score the user steers).
    func pull(_ attribute: DigimonAttribute, signals: GrowthSignals, baseline: GrowthSignals) -> Double {
        switch attribute {
        case .vaccine:
            // Daytime, steady, within limits.
            return (1 - signals.nightShare) * (signals.limitHits == 0 ? 1 : 0.5)
        case .data:
            // Several tools, many active days.
            return Double(min(signals.providerCount, 3)) / 3 * 0.5
                + min(Double(signals.activeDays.count) / 3, 1) * 0.5
        case .virus:
            // More night than *usual for this user*, or limits filled.
            return max(0, signals.nightShare - baseline.nightShare) * 2
                + Double(min(signals.limitHits, 3)) * 0.3
        case .free, .unknown:
            return 0.4
        }
    }

    struct Tendency: Equatable {
        let attribute: DigimonAttribute
        let pull: Double
        /// The attribute of the candidate it would evolve into now.
        let leading: Bool
        /// A route of this attribute is open now (false: the card's requirements are not met yet).
        var open = true
    }

    /// Which way it is growing: the attributes its next forms can have, how strongly the stage pulls
    /// toward each, and which one leads. Names stay hidden. Empty when there is no real fork.
    /// With `now`, the leading attribute is the one growth would take now, after the card's
    /// requirements (`growthOptions`), and the bars of routes the card keeps closed are marked. A
    /// fallback route shows only while growth would take it: more coding never opens it.
    func tendencies(for state: DigimonState, at now: Date? = nil) -> [Tendency] {
        guard let current = state.partner.speciesKey, state.partner.level != .ultimate else { return [] }
        let growingNow = now.map { growthOptions(for: state, at: $0).compactMap(catalog.species) }
        let line = catalog.lines[state.partner.lineID]
        let options = rankedOptions(for: state).filter { key in
            guard now != nil, let line, catalog.condition(from: current, to: key, in: line)?.fallback == true else { return true }
            return growingNow?.contains { $0.key == key } ?? true
        }.compactMap(catalog.species)
        let attributes = Set(options.map(\.attribute))
        let growing = growingNow ?? options
        guard attributes.count > 1, let lead = (growing.first ?? options.first)?.attribute else { return [] }
        let openAttributes = Set(growing.map(\.attribute))
        let order: [DigimonAttribute] = [.vaccine, .data, .virus, .free, .unknown]
        return order.filter(attributes.contains).map {
            Tendency(attribute: $0, pull: pull($0, signals: state.partner.stageSignals, baseline: state.lifetimeSignals),
                     leading: $0 == lead, open: openAttributes.contains($0))
        }
    }

    // MARK: Chance (step 14)

    /// The draw among the open routes (docs/digimon/step14-chance-evolution.md, user decisions
    /// 2026-11-21): a base, the stage's tendency toward the candidate's attribute (`pull`), a bonus
    /// for keeping the current Digimon's attribute, and a little more for a canon route.
    static let drawBase = 0.2
    static let sameAttributeBonus = 0.5
    static let canonBonus = 0.15
    /// Care (step 31) leans the draw toward the canon route a little more: this much per care, up to
    /// `careCap` of them (at most +0.3, next to the same attribute's +0.5).
    static let careCanonBonus = 0.05
    static let careCap = 6

    /// How strongly a candidate pulls in the draw. An evolution charm (step 19) adds
    /// `ShopRules.charmBonus` to the candidates of its attribute.
    func drawWeight(_ key: String, for state: DigimonState) -> Double {
        guard let target = catalog.species(key) else { return Self.drawBase }
        var weight = Self.drawBase + pull(target.attribute, signals: state.partner.stageSignals,
                                          baseline: state.lifetimeSignals)
        if let charm = state.shop?.charm, charm == target.attribute { weight += ShopRules.charmBonus }
        if let current = state.partner.speciesKey {
            if catalog.species(current)?.attribute == target.attribute { weight += Self.sameAttributeBonus }
            if let line = catalog.lines[state.partner.lineID],
               catalog.nextEvolutions(from: current, in: line).first(where: { $0.to == key })?.canon == true {
                weight += Self.canonBonus + Self.careCanonBonus * Double(min(state.partner.stageSignals.care, Self.careCap))
            }
        }
        return weight
    }

    /// The form growth takes among `options` (the routes the card opened, best first), drawn by
    /// `drawWeight` instead of always the best. Certain as before: a single route, an earned hidden
    /// evolution, and a stage without a start time (it began before stages were timed). The draw is
    /// seeded from the player, the stage's start and the current Digimon, so restarting the app,
    /// growing again later or restoring a backup gives the same Digimon.
    func drawEvolution(from options: [String], for state: DigimonState) -> String {
        guard let first = options.first else { return "" }
        if let hidden = options.first(where: { rules.hidden[$0] != nil }) { return hidden }
        guard isDrawn(options, for: state), let started = state.partner.stageStartedAt,
              let current = state.partner.speciesKey else { return first }
        let weights = options.map { drawWeight($0, for: state) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return first }
        var rng = SeededGenerator(seed: DigimonBattle.fnv1a(
            "evolve|\(state.playerID ?? "")|\(started.timeIntervalSinceReferenceDate)|\(current)"))
        let roll = Double(rng.next() >> 11) / Double(UInt64(1) << 53) * total
        var sum = 0.0
        for (key, weight) in zip(options, weights) {
            sum += weight
            if roll < sum { return key }
        }
        return options[options.count - 1]
    }

    // MARK: Growth

    private func advance(_ state: inout DigimonState, at date: Date) -> [DigimonEvent] {
        var events: [DigimonEvent] = []
        while state.pendingChoice == nil, state.eggChoiceOfferedAt == nil,
              state.partner.stageExp >= growth.threshold(for: state.partner.level) {
            // A stage that can merge waits for a friend's code (`jogress`), and one that can armor-evolve
            // with a Digimental the user owns waits for the user (`useDigimental`). Both waits open
            // together and run side by side, each up to its own time; it grows as usual once neither
            // is open, so one never holds the other back.
            var waiting = false
            if state.jogressWait?.over != true {
                let merges = jogressOptions(for: state)
                if !merges.isEmpty {
                    if state.jogressWait == nil {
                        state.jogressWait = JogressWait(openedAt: date, over: false)
                        events.append(.jogressOffered(options: merges.map(\.to).orderedUnique()))
                    }
                    if let wait = state.jogressWait, date.timeIntervalSince(wait.openedAt) < growth.jogressWait {
                        waiting = true
                    } else {
                        state.jogressWait?.over = true
                    }
                }
            }
            if state.armorWait?.over != true {
                let armors = usableArmorOptions(for: state)
                if !armors.isEmpty {
                    if state.armorWait == nil {
                        state.armorWait = JogressWait(openedAt: date, over: false)
                        events.append(.armorOffered(options: armors.map(\.to).orderedUnique()))
                    }
                    if let wait = state.armorWait, date.timeIntervalSince(wait.openedAt) < growth.armorWait {
                        waiting = true
                    } else {
                        state.armorWait?.over = true
                    }
                }
            }
            if waiting { break }
            let open = growthOptions(for: state, at: date)
            let options = Array(open.prefix(growth.maxChoices))
            if !rules.friendJogress, let jogress = rules.specialJogress(for: state, in: catalog) {
                events += evolve(&state, to: jogress.to, at: date)   // instead of graduating
            } else if state.partner.level == .ultimate || options.isEmpty {
                events += graduate(&state, at: date)
            } else if !growth.userPicksEvolution {
                let drawn = drawEvolution(from: open, for: state)
                // The charm is used up only by a draw it made a difference to (step 19).
                if let charm = state.shop?.charm, charmApplies(charm, to: open, for: state) {
                    state.shop?.charm = nil
                    events.append(.charmUsed(charm))
                }
                events += evolve(&state, to: drawn, at: date)
            } else if options.count == 1 {
                events += evolve(&state, to: options[0], at: date)
            } else {
                state.pendingChoice = PendingChoice(candidates: options, offeredAt: date)
                state.partner.stageExp = growth.threshold(for: state.partner.level)
                events.append(.choiceOffered(candidates: options))
            }
        }
        return events
    }

    private func evolve(_ state: inout DigimonState, to key: String, at date: Date) -> [DigimonEvent] {
        guard let species = catalog.species(key) else { return [] }
        let previous = state.partner.speciesKey
        let leftover = max(0, state.partner.stageExp - growth.threshold(for: state.partner.level))
        state.partner.speciesKey = key
        state.partner.level = species.level
        state.partner.stageExp = leftover
        state.partner.stageSignals = GrowthSignals()
        state.partner.stageStartedAt = date
        state.jogressWait = nil
        state.armorWait = nil
        state.partner.path.append(key)
        let new = state.dex.insert(key).inserted
        state.eggOffer = nil   // hatched: the draw is used up
        // Only a Digimon raised for the first time can complete a line, so a line complete before an
        // update never celebrates again (step 26).
        let completed: [DigimonEvent] = !new ? [] : catalog.lines.values
            .filter { $0.members.contains(key) && DigimonDex.lineProgress($0, dex: state.dex).complete }
            .map(\.id).sorted().map { .lineCompleted(lineID: $0) }
        if let previous {
            state.discoveredEvolutions.insert("\(previous)>\(key)")
            return [.evolved(from: previous, to: key)] + completed
        }
        return [.hatched(species: key)] + completed
    }

    private func graduate(_ state: inout DigimonState, at date: Date) -> [DigimonEvent] {
        let line = state.partner.lineID
        let path = state.partner.path
        state.graduates.append(GraduateRecord(lineID: line, path: path, graduatedAt: date))
        state.partner = DigimonPartner(lineID: line, speciesKey: nil, level: .digitama)
        state.pendingChoice = nil
        state.jogressWait = nil
        state.armorWait = nil
        offerEggLines(&state, at: date)   // the new egg waits for the user to pick its line
        return [.graduated(lineID: line, path: path), .newEgg(lineID: state.partner.lineID)]
    }

    func dayKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// SplitMix64: a small seeded generator, so a draw can be repeated exactly (and tested).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: Battles

extension EvolutionEngine {
    /// The user's side of a battle. The same code within a stage and a day; nil for an egg.
    func myFighter(_ state: inout DigimonState, at now: Date) -> BattleFighter? {
        guard let key = state.partner.speciesKey, let species = catalog.species(key) else { return nil }
        let player = ensurePlayerID(&state)
        let day = dayKey(now)
        let stage = Int64(state.partner.stageStartedAt?.timeIntervalSince1970 ?? 0)
        var book = state.battleBook ?? BattleBook()
        let raised = state.dex.sorted()
        if let code = book.myCode, code.species == key, code.stage == stage, code.day == day, code.player == player,
           code.raised == raised {
            return code
        }
        let p = performance(for: state, at: now)
        let code = BattleFighter(player: player, species: key, level: species.level,
                                 training: Int(((p.vital + p.trophies) / 2 * 100).rounded()), stage: stage, day: day,
                                 nonce: DigimonBattle.fnv1a("\(player)|\(stage)|\(day)|\(key)"), issuedAt: now, raised: raised)
        book.myCode = code
        state.battleBook = book
        return code
    }

    /// Practice against a wild Digimon of the same level, up to `practiceLimit` a day
    /// (`practiceBattlesPerDay`, more on a day of fighting spirit). nil for an egg or when today's
    /// practice is used up.
    func practiceBattle(_ state: inout DigimonState, at now: Date,
                        rng: inout some RandomNumberGenerator) -> (foe: BattleFighter, result: BattleResult)? {
        var book = state.battleBook ?? BattleBook()
        let day = dayKey(now)
        if book.practiceDay != day { book.practiceDay = day; book.practiceToday = 0 }
        guard book.practiceToday < practiceLimit(state, at: now), let me = myFighter(&state, at: now) else { return nil }
        book.myCode = state.battleBook?.myCode
        book.practiceToday += 1
        state.battleBook = book
        let foe = DigimonBattle.wildFoe(for: me, catalog: catalog, rng: &rng, at: now)
        let result = DigimonBattle.fight(me: me, foe: foe, catalog: catalog)
        recordBattle(&state, won: result.won, weight: 1)
        return (foe, result)
    }

    /// A battle with another user's code. Each code counts once.
    func codeBattle(_ state: inout DigimonState, code: String, at now: Date) throws -> (foe: BattleFighter, result: BattleResult) {
        let foe = try BattleCode.decode(code, catalog: catalog, now: now)
        guard let me = myFighter(&state, at: now) else { throw BattleCodeError.unsupported }
        guard foe.player != me.player else { throw BattleCodeError.ownCode }
        var book = state.battleBook ?? BattleBook()
        let seen = "\(foe.player):\(foe.nonce)"
        guard !book.fought.contains(seen) else { throw BattleCodeError.alreadyFought }
        book.fought = Array((book.fought + [seen]).suffix(BattleBook.limit))
        state.battleBook = book
        let result = DigimonBattle.fight(me: me, foe: foe, catalog: catalog)
        recordBattle(&state, won: result.won, weight: growth.codeBattleWeight)
        return (foe, result)
    }

    func recordBattle(_ state: inout DigimonState, won: Bool, weight: Int) {
        for keyPath in [\DigimonState.partner.stageSignals, \DigimonState.lifetimeSignals] {
            state[keyPath: keyPath].battles += weight
            if won { state[keyPath: keyPath].battleWins += weight }
        }
    }

    func practiceLeft(_ state: DigimonState, at now: Date) -> Int {
        let limit = practiceLimit(state, at: now)
        guard let book = state.battleBook, book.practiceDay == dayKey(now) else { return limit }
        return max(0, limit - book.practiceToday)
    }
}

enum JogressError: Error, Equatable {
    /// No merge is open: the stage is not full, has no Jogress route, or the wait is over.
    case notOpen
    /// The friend's Digimon (this species) is not a partner any route here takes.
    case partnerDoesNotFit(species: String)
    /// This code was already used for a Jogress.
    case alreadyUsed
}

// MARK: Jogress with a friend's code
//
// A full stage with a Jogress route waits up to `GrowthRules.jogressWait` for a friend's code (the
// same code as for battles). A code whose Digimon fits a route merges into its result; without one
// the stage grows as usual. A named Jogress between two Ultimates (War Greymon + Metal Garurumon)
// also needs the partner raised before.

extension EvolutionEngine {
    /// The merges this stage could do with a fitting friend's code: the card's Jogress routes from this
    /// Digimon, or for an Ultimate the named Jogress whose partner the user raised before.
    func jogressOptions(for state: DigimonState) -> [DigimonJogress] {
        guard rules.friendJogress, let current = state.partner.speciesKey,
              let line = catalog.lines[state.partner.lineID] else { return [] }
        if state.partner.level == .ultimate {
            return rules.specialJogress
                .filter { $0.from == current && state.dex.contains($0.partner) && line.members.contains($0.to)
                    && catalog.species($0.to) != nil }
                .map { DigimonJogress("\($0.from)>\($0.to)", species: $0.partner) }
        }
        return line.jogress.filter { $0.from == current && catalog.species($0.to) != nil }
    }

    func isJogressOpen(_ state: DigimonState) -> Bool { state.jogressWait?.over == false }

    /// When an open wait ends and the stage grows as usual.
    func jogressDeadline(_ state: DigimonState) -> Date? {
        guard let wait = state.jogressWait, !wait.over else { return nil }
        return wait.openedAt.addingTimeInterval(growth.jogressWait)
    }

    /// Merges with the friend's Digimon in the first code in `code`. On every card a partner fits at
    /// most one result per Digimon (`testAPartnerFitsAtMostOneResult`), so the code decides it: the one the
    /// friend raises now when it fits, else the first route (card order) that one the friend raised before
    /// fits (step 27; it was the one raised now only, so both had to be at the right stage at once).
    func jogress(_ state: inout DigimonState, code: String, at now: Date) throws -> (partner: BattleFighter, events: [DigimonEvent]) {
        guard isJogressOpen(state), let current = state.partner.speciesKey else { throw JogressError.notOpen }
        let partner = try BattleCode.decode(code, catalog: catalog, now: now)
        guard partner.player != state.playerID else { throw BattleCodeError.ownCode }
        let seen = "\(partner.player):\(partner.nonce)"
        guard !(state.jogressCodes ?? []).contains(seen) else { throw JogressError.alreadyUsed }
        // `decode` already refused a Digimon this catalog does not know (and leaves out raised ones it does not).
        let options = jogressOptions(for: state)
        let raisingNow = catalog.species(partner.species)
        let before = (partner.raised ?? []).compactMap(catalog.species)
        let match: (to: String, with: String)? = raisingNow.flatMap { s in options.first(where: { $0.accepts(s) }).map { ($0.to, s.key) } }
            ?? options.lazy.compactMap { o in before.first(where: o.accepts).map { (o.to, $0.key) } }.first
        guard let (to, with) = match else { throw JogressError.partnerDoesNotFit(species: partner.species) }
        state.jogressCodes = Array(((state.jogressCodes ?? []) + [seen]).suffix(BattleBook.limit))
        // Its .evolved is told as the merge; what follows it (a line completed) is kept.
        let raised = Array(evolve(&state, to: to, at: now).dropFirst())
        let events: [DigimonEvent] = [.jogressed(from: current, partner: with, to: to)] + raised + settle(&state, at: now)
        var merged = partner
        merged.species = with
        merged.level = catalog.species(with)?.level ?? partner.level
        return (merged, events)
    }

    /// Grows as usual now instead of waiting for a friend's code.
    @discardableResult
    func skipJogress(_ state: inout DigimonState, at date: Date) -> [DigimonEvent] {
        guard isJogressOpen(state) else { return [] }
        state.jogressWait?.over = true
        return settle(&state, at: date)
    }
}

/// An armor evolution and the Digimental it spends.
struct ArmorOption: Hashable, Identifiable, Sendable {
    let to: String
    let digimental: Digimental
    var id: String { "\(to)|\(digimental.rawValue)" }
}

enum ArmorError: Error, Equatable {
    /// No armor evolution is waiting: the stage is not full, or the wait is over.
    case notOpen
    /// This Armor is not one the current Digimon can take with a Digimental the user owns.
    case notOffered
}

// MARK: Armor evolution with a Digimental (step 13)
//
// A full stage whose Digimon has a Digimental route (`DigimonLine.digimentalSteps`) waits up to
// `GrowthRules.armorWait` when the user owns that Digimental. Using it spends one and evolves into the
// Armor; skipping it, or the time running out, grows as usual and keeps the Digimental.

extension EvolutionEngine {
    /// The armor evolutions the current Digimon could take now with a Digimental the user owns.
    func usableArmorOptions(for state: DigimonState) -> [ArmorOption] {
        let bag = state.digimentals ?? DigimentalBag()
        return armorOptions(for: state).filter { bag.owned($0.digimental) > 0 }
    }

    func isArmorOpen(_ state: DigimonState) -> Bool { state.armorWait?.over == false }

    /// When an open armor wait ends and the stage grows as usual.
    func armorDeadline(_ state: DigimonState) -> Date? {
        guard let wait = state.armorWait, !wait.over else { return nil }
        return wait.openedAt.addingTimeInterval(growth.armorWait)
    }

    /// Spends one Digimental and armor-evolves into `key`: `digimental` when given (a step two open,
    /// Wormmon > Kongoumon), else the first one the user owns for it. A Digimental chart route skips
    /// stages: the Armor's own stage is taken as it is (V-mon > Magnamon lands on an Ultimate).
    func useDigimental(_ state: inout DigimonState, to key: String, with digimental: Digimental? = nil,
                       at now: Date) throws -> [DigimonEvent] {
        guard isArmorOpen(state), let current = state.partner.speciesKey else { throw ArmorError.notOpen }
        guard let option = usableArmorOptions(for: state).first(where: { $0.to == key && (digimental ?? $0.digimental) == $0.digimental })
        else { throw ArmorError.notOffered }
        var bag = state.digimentals ?? DigimentalBag()
        bag.owned[option.digimental.rawValue] = bag.owned(option.digimental) - 1
        state.digimentals = bag
        // Its .evolved is told as the armor evolution; what follows it (a line completed) is kept.
        let raised = Array(evolve(&state, to: key, at: now).dropFirst())
        return [.armorEvolved(from: current, to: key, digimental: option.digimental)] + raised + settle(&state, at: now)
    }

    /// Grows as usual now instead of using a Digimental (it is kept).
    @discardableResult
    func skipArmor(_ state: inout DigimonState, at date: Date) -> [DigimonEvent] {
        guard isArmorOpen(state) else { return [] }
        state.armorWait?.over = true
        return settle(&state, at: date)
    }
}

extension Array where Element: Hashable {
    /// The elements in order, each once.
    func orderedUnique() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
