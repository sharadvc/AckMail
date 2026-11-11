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
            } else {
                Image(systemName: "envelope.fill")
                    .resizable().scaledToFit().padding(size * 0.22)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: size * 0.23).fill(Theme.accent))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("AckMail")
    }
}
