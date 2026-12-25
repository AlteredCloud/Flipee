import SwiftUI

extension Color {
    init(_ light: UInt32, _ dark: UInt32) {
        self.init(uiColor: UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }

    static let wallTop = Color(0x2F8F5E, 0x1E3A2B), wallBottom = Color(0x14532F, 0x0B1610)
    static let ink = Color(0x121915, 0xF3F8F4), soft = Color(0x35423A, 0xC3D1C8), paper = Color(0xFAFDFB, 0x17241C)
    static let accent = Color(0xC2500A, 0xFF8A45)
    static let buy = Color(0x0B5A2E, 0x8FE6B3), offer = Color(0x7A4300, 0xFFD27A), pass = Color(0xB52713, 0xFFAB9B)
}

extension View {
    /// Apple's Liquid Glass on iOS 26 and later, frosted glass before that.
    @ViewBuilder func glass(_ radius: CGFloat = 28) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(Color.paper.opacity(0.7)), in: shape)
        } else {
            background(Color.paper.opacity(0.6), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
        }
    }

    /// Plain tint for things that already sit on glass. Glass on glass looks muddy and costs battery.
    func inset(_ radius: CGFloat = 16) -> some View {
        background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct SoftButton: ButtonStyle {
    var strong = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: strong ? 56 : 46)
            .foregroundStyle(strong ? Color.paper : Color.ink)
            .background(strong ? Color.ink : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: strong ? 20 : 15, style: .continuous))
            .contentShape(Rectangle())
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .opacity(c.isPressed ? 0.85 : 1)
    }
}

/// Plain green behind the glass, the same as the app icon.
struct Backdrop: View {
    var body: some View {
        LinearGradient(colors: [.wallTop, .wallBottom], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
