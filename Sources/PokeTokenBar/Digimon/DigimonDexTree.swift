import SwiftUI

/// A line as an evolution tree (step 32): the levels top to bottom, each Digimon a small picture, the
/// evolutions as lines. The routes the user has walked are drawn bold; a branch never taken stays a faint
/// line to a silhouette, so the fork shows but not where it goes. Pure, so tests can check it.
struct DigimonDexTree: Equatable {
    struct Edge: Equatable, Hashable {
        let from: String
        let to: String
        /// The user has seen this evolution happen.
        let discovered: Bool
        /// A graduate or the partner walked it.
        let walked: Bool
    }

    /// Each level's entries, ordered so the lines cross as little as a simple pass can manage.
    let rows: [DigimonDex.Row]
    let edges: [Edge]
    /// Every form a graduate grew through (any line: a form shared by lines counts in each).
    let graduated: Set<String>

    init(rows: [DigimonDex.Row], state: DigimonState, lineID: String) {
        self.rows = Self.ordered(rows)
        var walks = state.graduates.filter { $0.lineID == lineID }.map(\.path)
        if state.partner.lineID == lineID { walks.append(state.partner.path) }
        let walkedSteps = Set(walks.flatMap { path in zip(path, path.dropFirst()).map { "\($0)>\($1)" } })
        let shown = Set(rows.flatMap(\.entries).map(\.id))
        var seen = Set<String>()
        edges = rows.flatMap(\.entries).flatMap { entry in
            entry.next.filter { shown.contains($0.key) }.map {
                Edge(from: entry.id, to: $0.key, discovered: $0.discovered,
                     walked: walkedSteps.contains("\(entry.id)>\($0.key)"))
            }
        }.filter { seen.insert("\($0.from)>\($0.to)").inserted }
        graduated = Set(state.graduates.flatMap(\.path))
    }

    /// The first level keeps the catalog's order; each later one sorts by where its parents sit above
    /// (their mean place, 0...1), a Digimon with no parent above keeping its own place.
    static func ordered(_ rows: [DigimonDex.Row]) -> [DigimonDex.Row] {
        var place: [String: Double] = [:]
        var result: [DigimonDex.Row] = []
        for row in rows {
            let n = row.entries.count
            let keyed = row.entries.enumerated().map { i, entry -> (Double, Int, DigimonDex.Entry) in
                let own = n > 1 ? Double(i) / Double(n - 1) : 0.5
                let parents = entry.previous.compactMap { place[$0.key] }
                let key = parents.isEmpty ? own : parents.reduce(0, +) / Double(parents.count)
                return (key, i, entry)
            }
            let sorted = keyed.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }.map(\.2)
            for (i, entry) in sorted.enumerated() {
                place[entry.id] = n > 1 ? Double(i) / Double(n - 1) : 0.5
            }
            result.append(DigimonDex.Row(level: row.level, entries: sorted))
        }
        return result
    }

    /// The centre of each Digimon in a box `width` wide, the levels `rowHeight` apart. Each level is
    /// centred and spaced at most `maxStep` apart.
    func positions(width: CGFloat, rowHeight: CGFloat, maxStep: CGFloat) -> [String: CGPoint] {
        var result: [String: CGPoint] = [:]
        for (r, row) in rows.enumerated() {
            let n = CGFloat(row.entries.count)
            let step = min(maxStep, width / max(n, 1))
            let start = (width - step * n) / 2 + step / 2
            for (i, entry) in row.entries.enumerated() where result[entry.id] == nil {
                result[entry.id] = CGPoint(x: start + step * CGFloat(i), y: rowHeight * (CGFloat(r) + 0.5))
            }
        }
        return result
    }

    /// The side of a Digimon's picture for a level this many wide.
    static func nodeSize(width: CGFloat, widest: Int, maxStep: CGFloat) -> CGFloat {
        min(maxStep, width / CGFloat(max(widest, 1))) - 4
    }
}

/// How far the user has come with one Digimon (step 32): the dex card opens up a bit more at each.
enum DigimonDexTier: Int, Comparable, CaseIterable {
    case unknown, met, raised, graduated

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    static func of(_ entry: DigimonDex.Entry, graduated: Set<String>) -> Self {
        if graduated.contains(entry.id) { return .graduated }
        if entry.seen { return .raised }
        return entry.sighted ? .met : .unknown
    }
}

/// A graduated form's record (step 32): the first graduation it was part of and how many there were.
struct DigimonDexRecord: Equatable {
    let firstGraduation: Date
    let graduations: Int

    static func of(_ key: String, graduates: [GraduateRecord]) -> Self? {
        let mine = graduates.filter { $0.path.contains(key) }
        guard let first = mine.map(\.graduatedAt).min() else { return nil }
        return Self(firstGraduation: first, graduations: mine.count)
    }
}

/// The tree drawn: the level names on the left, the evolutions as lines, the Digimon as buttons.
@MainActor
struct DigimonDexTreeView: View {
    let tree: DigimonDexTree
    let hub: DigimonSceneHub
    let partnerKey: String?
    let t: DigimonText
    @Binding var selected: String?

    static let labelWidth: CGFloat = 40
    /// Wide enough that a short line fills the popover (step 32: the tree takes the whole tab).
    static let maxStep: CGFloat = 76
    @State private var width: CGFloat = 280

    private var side: CGFloat {
        DigimonDexTree.nodeSize(width: width, widest: tree.rows.map(\.entries.count).max() ?? 1, maxStep: Self.maxStep)
    }
    /// The picture plus room for the lines between levels.
    private var rowHeight: CGFloat { max(46, side + 24) }

    var body: some View {
        let points = tree.positions(width: width, rowHeight: rowHeight, maxStep: Self.maxStep)
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(tree.rows) { row in
                    Text(t.level(row.level))
                        .font(.system(size: 9)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: Self.labelWidth, height: rowHeight, alignment: .leading)
                }
            }
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in draw(context: context, points: points) }
                ForEach(tree.rows.flatMap(\.entries)) { entry in
                    if let point = points[entry.id] {
                        node(entry, side: side).position(point)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: rowHeight * CGFloat(tree.rows.count))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    private func draw(context: GraphicsContext, points: [String: CGPoint]) {
        // Faint first, the walked routes last so they sit on top.
        let order = tree.edges.sorted { rank($0) < rank($1) }
        for edge in order {
            guard let a = points[edge.from], let b = points[edge.to] else { continue }
            var path = Path()
            path.move(to: a)
            let mid = (a.y + b.y) / 2
            path.addCurve(to: b, control1: CGPoint(x: a.x, y: mid), control2: CGPoint(x: b.x, y: mid))
            let touchesSelected = selected != nil && (edge.from == selected || edge.to == selected)
            if edge.walked {
                context.stroke(path, with: .color(.accentColor), lineWidth: 2.6)
            } else if touchesSelected {
                context.stroke(path, with: .color(.accentColor.opacity(0.6)),
                               style: StrokeStyle(lineWidth: 1.4, dash: edge.discovered ? [] : [3, 2]))
            } else if edge.discovered {
                context.stroke(path, with: .color(.secondary.opacity(0.55)), lineWidth: 1)
            } else {
                context.stroke(path, with: .color(.secondary.opacity(0.2)),
                               style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
    }

    private func rank(_ edge: DigimonDexTree.Edge) -> Int {
        if edge.walked { return 3 }
        if selected != nil && (edge.from == selected || edge.to == selected) { return 2 }
        return edge.discovered ? 1 : 0
    }

    private func node(_ entry: DigimonDex.Entry, side: CGFloat) -> some View {
        let isSelected = selected == entry.id
        let isPartner = partnerKey == entry.id
        let tier = DigimonDexTier.of(entry, graduated: tree.graduated)
        let ring: Color = isSelected || isPartner ? .accentColor
            : tier == .graduated ? DigimonDexView.gold
            : Color.secondary.opacity(tier == .unknown ? 0.15 : 0.35)
        return Button {
            selected = isSelected ? nil : entry.id
        } label: {
            PixelSprite(data: hub.icons[entry.id], silhouette: tier == .unknown)
                .padding(2)
                .frame(width: side, height: side)
                .background(Circle().fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(Circle().strokeBorder(ring, lineWidth: isSelected ? 2.2 : tier == .graduated || isPartner ? 1.6 : 1))
        }
        .buttonStyle(.plain)
        .help(tier == .unknown ? t.unknownName : t.name(entry.species))
        .accessibilityLabel(tier == .unknown ? t.unknownName : t.name(entry.species))
        .task(id: entry.id) { _ = await hub.image(for: entry.id) }
    }
}

extension DigimonText {
    var dexTierMet: String { ko ? "만남" : "Met" }
    var dexTierRaised: String { ko ? "키움" : "Raised" }
    var dexTierGraduated: String { ko ? "졸업" : "Graduated" }
    func dexTier(_ tier: DigimonDexTier) -> String {
        switch tier {
        case .unknown: return unknownName
        case .met: return dexTierMet
        case .raised: return dexTierRaised
        case .graduated: return dexTierGraduated
        }
    }
    /// What the next step opens on the card.
    func dexTierNext(_ tier: DigimonDexTier) -> String? {
        switch tier {
        case .unknown, .met: return ko ? "키우면 속성과 필살기가 열려요." : "Raise it to see its attribute and move."
        case .raised: return ko ? "이 모습을 거쳐 졸업하면 기록이 남아요." : "Graduate through this form to keep a record."
        case .graduated: return nil
        }
    }
    func dexFirstGraduation(_ date: Date) -> String {
        let day = date.formatted(.dateTime.year().month().day().locale(Locale(identifier: ko ? "ko_KR" : "en_US")))
        return ko ? "처음 졸업: \(day)" : "First graduated: \(day)"
    }
    func dexGraduations(_ n: Int) -> String {
        ko ? "이 모습을 거쳐 졸업: \(n)번" : (n == 1 ? "Graduated through it once" : "Graduated through it \(n) times")
    }
}
