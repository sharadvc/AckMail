import SwiftUI
import AppKit

struct BrandLogo: View {
    let size: CGFloat
    private static let artwork: NSImage? = {
        guard let url = Bundle.main.url(forResource: "BoopLogo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        Group {
            if let image = Self.artwork {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .frame(width: size * 1.28, height: size * 1.28)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
            } else {
                Image(systemName: "envelope.fill")
                    .resizable().scaledToFit().padding(size * 0.22)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).fill(Theme.accent))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("AckMail")
    }
}
