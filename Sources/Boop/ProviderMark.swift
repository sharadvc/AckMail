import SwiftUI

/// Bold, crisp brand mark per mail provider.
struct ProviderMark: View {
    let preset: Preset
    var size: CGFloat = 22

    var body: some View {
        let r = size * 0.26
        switch preset {
        case .gmail:
            GmailM()
                .frame(width: size, height: size)
        case .outlook:
            OutlookMark()
                .frame(width: size, height: size)
        case .icloud:
            ZStack {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.28, green: 0.72, blue: 1.0), Color(red: 0.08, green: 0.45, blue: 0.96)],
                                         startPoint: .top, endPoint: .bottom))
                Image(systemName: "icloud.fill")
                    .font(.system(size: size * 0.62, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        case .yahoo:
            ZStack {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.47, green: 0.12, blue: 0.92), Color(red: 0.34, green: 0.04, blue: 0.76)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Text("y!")
                    .font(.system(size: size * 0.62, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        case .aol:
            letter("AOL", bg: Color(red: 0.11, green: 0.11, blue: 0.13), r: r, scale: 0.32)
        case .fastmail:
            letter("F", bg: Color(red: 0.02, green: 0.44, blue: 0.84), r: r)
        case .zoho:
            letter("Z", bg: Color(red: 0.89, green: 0.16, blue: 0.16), r: r)
        case .proton:
            letter("P", bg: Color(red: 0.43, green: 0.28, blue: 0.92), r: r)
        case .custom:
            ZStack {
                RoundedRectangle(cornerRadius: r, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 1.0, green: 0.78, blue: 0.14), Color(red: 0.94, green: 0.56, blue: 0.06)],
                                         startPoint: .top, endPoint: .bottom))
                Image(systemName: "envelope.fill")
                    .font(.system(size: size * 0.58, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        }
    }

    private func letter(_ text: String, bg: Color, r: CGFloat, scale: CGFloat = 0.56) -> some View {
        Text(text)
            .font(.system(size: size * scale, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(bg))
    }
}

/// Bold Gmail "M" with crisp rounded uprights and full 4-color Google palette.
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
            let blue = Color(red: 0.22, green: 0.49, blue: 0.96)
            let green = Color(red: 0.16, green: 0.66, blue: 0.32)
            let red = Color(red: 0.92, green: 0.24, blue: 0.19)
            let darkRed = Color(red: 0.77, green: 0.13, blue: 0.12)
            let yellow = Color(red: 0.99, green: 0.74, blue: 0.02)

            // Left blue upright
            poly([(2, 7.5), (6.5, 11), (6.5, 20.5), (3.5, 20.5), (2, 19)], blue)
            // Right green upright
            poly([(22, 7.5), (17.5, 11), (17.5, 20.5), (20.5, 20.5), (22, 19)], green)
            // Center red V
            poly([(6.5, 6), (12, 10.6), (17.5, 6), (17.5, 11.4), (12, 15.8), (6.5, 11.4)], red)
            // Top-left dark-red shoulder
            poly([(2, 6), (3.6, 4.4), (6.5, 6), (6.5, 11.4), (2, 7.8)], darkRed)
            // Top-right yellow shoulder
            poly([(22, 6), (20.4, 4.4), (17.5, 6), (17.5, 11.4), (22, 7.8)], yellow)
        }
    }
}

/// Bold Outlook mark: rich blue layered envelope + crisp white "O" badge.
private struct OutlookMark: View {
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.26, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.15, green: 0.62, blue: 0.98), Color(red: 0.02, green: 0.40, blue: 0.82)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                // Envelope flap highlight
                Path { p in
                    p.move(to: CGPoint(x: s * 0.16, y: s * 0.28))
                    p.addLine(to: CGPoint(x: s * 0.50, y: s * 0.54))
                    p.addLine(to: CGPoint(x: s * 0.84, y: s * 0.28))
                }
                .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: max(1.2, s * 0.08), lineCap: .round, lineJoin: .round))

                Text("O")
                    .font(.system(size: s * 0.56, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
    }
}
