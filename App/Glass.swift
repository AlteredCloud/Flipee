import SwiftUI

extension Color {
    init(_ light: UInt32, _ dark: UInt32) {
        self.init(uiColor: UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }

    static let wall = Color(0xF6C945, 0x33201B), floor = Color(0xE9AE2C, 0x241511)
    static let ink = Color(0x1D1713, 0xFFF6EA), soft = Color(0x4C4138, 0xDCCABB), paper = Color(0xFFFAF0, 0x33221D)
    static let denim = Color(0x2C5FD6, 0x5B86EE)
    static let buy = Color(0x1B49C4, 0xA9C3FF), offer = Color(0x7A4300, 0xFFD27A), pass = Color(0xB52713, 0xFFAB9B)
}

extension View {
    /// Apple's Liquid Glass on iOS 26 and later, frosted glass before that.
    @ViewBuilder func glass(_ radius: CGFloat = 28) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(Color.paper.opacity(0.5)), in: shape)
        } else {
            background(Color.paper.opacity(0.35), in: shape)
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

/// A clothes rail behind the glass. Drawn once, never animated.
struct Rack: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.wall))
            let k = max(size.width / 1200, size.height / 900)
            ctx.translateBy(x: (size.width - 1200 * k) / 2, y: 0)
            ctx.scaleBy(x: k, y: k)
            ctx.fill(Path(CGRect(x: 0, y: 770, width: 1200, height: 200)), with: .color(.floor))
            var clothes = ctx
            clothes.opacity = scheme == .dark ? 0.72 : 1
            for (x, kind, color) in Self.hanging { Self.draw(kind, x, color, in: clothes) }
            ctx.fill(Path(CGRect(x: 0, y: 76, width: 1200, height: 13)), with: .color(Self.wood))
        }
        .drawingGroup()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private enum Kind { case tee, jacket, hood }
    private static let wood = Color(0x5A4638, 0x5A4638)
    private static let hanging: [(CGFloat, Kind, Color)] = [
        (130, .hood, Color(0xE2452C, 0xE2452C)), (1080, .hood, Color(0x1F7A78, 0x1F7A78)),
        (350, .tee, Color(0xFFF1D6, 0xFFF1D6)), (870, .tee, Color(0xF08DB0, 0xF08DB0)),
        (715, .hood, Color(0xE2452C, 0xE2452C)), (520, .jacket, Color(0x2C5FD6, 0x2C5FD6)),
    ]

    private static func shape(_ p: [CGFloat]) -> Path {
        Path { path in
            path.move(to: CGPoint(x: p[0], y: p[1]))
            for n in stride(from: 2, to: p.count, by: 2) { path.addLine(to: CGPoint(x: p[n], y: p[n + 1])) }
            path.closeSubpath()
        }
    }

    private static func draw(_ kind: Kind, _ x: CGFloat, _ color: Color, in base: GraphicsContext) {
        var c = base
        c.translateBy(x: x, y: 94)
        var hook = Path()
        hook.move(to: CGPoint(x: 0, y: 40)); hook.addLine(to: CGPoint(x: 0, y: -18))
        hook.move(to: CGPoint(x: -86, y: 84)); hook.addLine(to: CGPoint(x: 0, y: 40)); hook.addLine(to: CGPoint(x: 86, y: 84))
        c.stroke(hook, with: .color(wood), style: StrokeStyle(lineWidth: 7, lineCap: .round))

        let body: Path
        switch kind {
        case .tee: body = shape([-46, 62, -150, 104, -196, 252, -128, 276, -116, 226, -116, 560, 116, 560, 116, 226, 128, 276, 196, 252, 150, 104, 46, 62, 0, 84])
        case .jacket: body = shape([-58, 58, -160, 108, -204, 470, -134, 482, -122, 300, -122, 600, 122, 600, 122, 300, 134, 482, 204, 470, 160, 108, 58, 58, 0, 96])
        case .hood: body = shape([-70, 78, -52, 34, 0, 22, 52, 34, 70, 78, 156, 122, 198, 476, 130, 488, 118, 310, 118, 590, -118, 590, -118, 310, -130, 488, -198, 476, -156, 122])
        }
        c.fill(body, with: .color(color))
        var shade = c
        shade.clip(to: body)
        shade.fill(Path(CGRect(x: 24, y: 0, width: 220, height: 640)), with: .color(.black.opacity(0.14)))

        switch kind {
        case .tee: break
        case .jacket:
            c.fill(shape([-58, 58, 0, 96, 58, 58, 74, 122, 0, 168, -74, 122]), with: .color(Color(0x8B4A23, 0x8B4A23)))
            var seams = Path()
            seams.move(to: CGPoint(x: 0, y: 168)); seams.addLine(to: CGPoint(x: 0, y: 600))
            seams.addRect(CGRect(x: -92, y: 262, width: 62, height: 66)); seams.addRect(CGRect(x: 30, y: 262, width: 62, height: 66))
            c.stroke(seams, with: .color(.white.opacity(0.5)), lineWidth: 5)
        case .hood:
            c.fill(Path(ellipseIn: CGRect(x: -40, y: 52, width: 80, height: 92)), with: .color(.black.opacity(0.28)))
            c.fill(shape([-78, 420, 78, 420, 96, 512, -96, 512]), with: .color(.black.opacity(0.12)))
        }
    }
}
