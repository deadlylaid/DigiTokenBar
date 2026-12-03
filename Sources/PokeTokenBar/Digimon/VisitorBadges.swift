import SwiftUI

/// Pixel icons for a visitor (home tidy, docs/digimon/step29-home-tidy.md): a crystal for how rare it is
/// (blue, purple, gold with more sparkles) and a NEW tag for one never seen. Drawn here, one point a pixel,
/// instead of the words "드문 손님" / "처음 봐요", which the help still says.
enum VisitorBadgeArt {
    /// k outline, w shine, then each colour's main (lower case) and shade (upper case), z sparkle.
    static let palette: [Character: String] = [
        "k": "1D2230", "w": "FFFFFF", "z": "FFF2A6",
        "b": "4A8CFF", "B": "2456C9", "l": "A9D1FF",
        "p": "A35CFF", "P": "6A2CC0", "q": "DCBCFF",
        "y": "FFCC33", "Y": "C98A00",
        "r": "FF4D5A",
    ]

    /// The crystal for a tier; none for a common visitor.
    static func crystal(_ tier: VisitorTier) -> [String]? {
        switch tier {
        case .common: return nil
        case .rare: return rare
        case .veryRare: return veryRare
        case .legendary: return legendary
        }
    }

    static let rare = [
        "....k....",
        "...klk...",
        "..klwBk..",
        ".klwbbBk.",
        "klwbbbBBk",
        ".kbbbbBk.",
        "..kbbBk..",
        "...kBk...",
        "....k....",
    ]
    static let veryRare = [
        ".........z.",
        "........zwz",
        "....k....z.",
        "...kqk.....",
        "..kqwPk....",
        ".kqwppPk...",
        "kqwpppPPk..",
        ".kppppPk...",
        "..kppPk....",
        "...kPk.....",
        "....k......",
    ]
    static let legendary = [
        ".............z.",
        "............zwz",
        ".z......k....z.",
        "zwz....kzk.....",
        ".z....kzwYk....",
        ".....kzwyyYk...",
        "....kzwyyyYYk..",
        ".....kyyyyYk...",
        "......kyyYk....",
        ".......kYk..z..",
        "........k..zwz.",
        "............z..",
    ]
    static let new = [
        "kkkkkkkkkkkkkkkkkkk",
        "krrrrrrrrrrrrrrrrrk",
        "krwrrrwrwwwwrwrrrwk",
        "krwwrrwrwrrrrwrrrwk",
        "krwrwrwrwwwrrwrwrwk",
        "krwrrwwrwrrrrwrwrwk",
        "krwrrrwrwwwwrrwrwrk",
        "krrrrrrrrrrrrrrrrrk",
        "kkkkkkkkkkkkkkkkkkk",
    ]
}

/// Draws a pixel map in `VisitorBadgeArt.palette`, one point a pixel, centred in `height` points.
@MainActor
struct PixelIcon: View {
    let rows: [String]
    var height: CGFloat = 12

    var body: some View {
        let w = CGFloat(rows.first?.count ?? 0), h = CGFloat(rows.count)
        Canvas { ctx, size in
            let oy = ((size.height - h) / 2).rounded(.down)
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let hex = VisitorBadgeArt.palette[ch] else { continue }
                    ctx.fill(Path(CGRect(x: CGFloat(x), y: oy + CGFloat(y), width: 1, height: 1)),
                             with: .color(Color(hexString: hex)))
                }
            }
        }
        .frame(width: w, height: max(h, height))
    }
}
