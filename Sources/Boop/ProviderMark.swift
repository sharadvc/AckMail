import SwiftUI

/// Small brand mark per mail provider. Drawn in code as simplified approximations of each provider's colours and
/// letterforms. These are not the official logo artwork.
struct ProviderMark: View {
    let preset: Preset
    var size: CGFloat = 22

    var body: some View {
        let r = size * 0.24
        switch preset {
        case .gmail:
            GmailM()
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(.white))
                .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Color.black.opacity(0.10)))
        case .outlook:
            letter("O", bg: Color(red: 0.00, green: 0.47, blue: 0.83), r: r)
        case .icloud:
            Image(systemName: "icloud.fill")
                .font(.system(size: size * 0.9))
                .foregroundStyle(LinearGradient(colors: [Color(red: 0.55, green: 0.80, blue: 1.0), Color(red: 0.10, green: 0.48, blue: 0.97)],
                                                startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
        case .yahoo:
            letter("Y!", bg: Color(red: 0.38, green: 0.00, blue: 0.82), r: r, scale: 0.42)
        case .aol:
            letter("AOL", bg: Color(red: 0.13, green: 0.13, blue: 0.13), r: r, scale: 0.30)
        case .fastmail:
            letter("F", bg: Color(red: 0.00, green: 0.44, blue: 0.80), r: r)
        case .zoho:
            letter("Z", bg: Color(red: 0.89, green: 0.15, blue: 0.15), r: r)
        case .proton:
            letter("P", bg: Color(red: 0.40, green: 0.30, blue: 0.85), r: r)
        case .custom:
            Image(systemName: "server.rack")
                .font(.system(size: size * 0.7))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }

    private func letter(_ text: String, bg: Color, r: CGFloat, scale: CGFloat = 0.52) -> some View {
        Text(text)
            .font(.system(size: size * scale, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(bg))
    }
}

/// Gmail's "M": two blue and green uprights with a red top wedge.
private struct GmailM: View {
    var body: some View {
        Canvas { ctx, sz in
            let s = sz.width / 24
            func poly(_ pts: [(CGFloat, CGFloat)], _ color: Color) {
                var p = Path()
                p.addLines(pts.map { CGPoint(x: $0.0 * s, y: $0.1 * s) })
                p.closeSubpath()
                ctx.fill(p, with: .color(color))
            }
            let blue = Color(red: 0.26, green: 0.52, blue: 0.96)
            let green = Color(red: 0.20, green: 0.66, blue: 0.33)
            let red = Color(red: 0.92, green: 0.26, blue: 0.21)
            let yellow = Color(red: 0.98, green: 0.74, blue: 0.02)
            poly([(4, 6), (7, 6), (7, 19), (4, 19)], blue)
            poly([(17, 6), (20, 6), (20, 19), (17, 19)], green)
            poly([(4, 6), (7, 6), (12, 11.5), (17, 6), (20, 6), (12, 14.5)], red)
            poly([(4, 6), (7, 6), (7, 9.5), (4, 9.5)], yellow)
        }
    }
}
