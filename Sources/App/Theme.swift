import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }
}

extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }
    static func dyn(_ l: UInt32, _ d: UInt32) -> Color { Color(UIColor.dynamic(l, d)) }
}

/// برندِ ترجمه‌یار: آبیِ اقیانوسی تا فیروزه‌ای (حسِ پل زدن میانِ زبان‌ها).
enum Theme {
    static let primary = Color.dyn(0x0B5CAD, 0x7DB9F2)
    static let gradA = Color(hex: 0x00B3A4)
    static let gradB = Color(hex: 0x1E88E5)
    static let gradC = Color(hex: 0x0B5CAD)
    static let green = Color.dyn(0x2E7D32, 0x66BB6A)
    static let bg = Color.dyn(0xF6FAFD, 0x0C141C)
    static let surface = Color.dyn(0xFFFFFF, 0x15202B)
    static let surface2 = Color.dyn(0xE6F1FB, 0x1E2D3B)
    static let stroke = Color.dyn(0xDCE8F3, 0x263646)
    static let text = Color.dyn(0x0E2236, 0xEAF2FA)
    static let muted = Color.dyn(0x587089, 0xA3B6C9)
    static let danger = Color.dyn(0xC0392B, 0xF87171)
    static let success = Color.dyn(0x2E7D32, 0x66BB6A)
    static let warnBg = Color.dyn(0xFFF3E0, 0x3A2A10)
    static let warnText = Color.dyn(0x5D4037, 0xFFC97A)

    static let gradient = LinearGradient(colors: [gradA, gradB, gradC], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let softGradient = LinearGradient(colors: [gradA.opacity(0.18), gradC.opacity(0.10)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)

    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Vazirmatn-Bold" : "Vazirmatn-Regular", size: size, relativeTo: size > 20 ? .title2 : .body)
    }

    static func uiFont(_ size: CGFloat, bold: Bool = false) -> UIFont {
        UIFont(name: bold ? "Vazirmatn-Bold" : "Vazirmatn-Regular", size: size) ?? .systemFont(ofSize: size)
    }
}

struct Card: ViewModifier {
    var radius: CGFloat = 20
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.stroke, lineWidth: 0.6))
            .shadow(color: Color.black.opacity(0.045), radius: 10, x: 0, y: 4)
    }
}

extension View {
    func card(radius: CGFloat = 20, padding: CGFloat = 16) -> some View { modifier(Card(radius: radius, padding: padding)) }
}

struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String?
    var busy = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: { Haptic.tap(); action() }) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) } else if let i = icon { Image(systemName: i).font(.system(size: 15, weight: .bold)) }
                Text(title).font(Theme.font(16, bold: true))
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.gradient))
            .shadow(color: Theme.gradC.opacity(0.3), radius: 14, x: 0, y: 8)
            .opacity(disabled ? 0.5 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(disabled || busy)
    }
}

struct SecondaryButton: View {
    let title: String
    var icon: String?
    let action: () -> Void
    var body: some View {
        Button(action: { Haptic.tap(); action() }) {
            HStack(spacing: 7) {
                if let i = icon { Image(systemName: i).font(.system(size: 14, weight: .semibold)) }
                Text(title).font(Theme.font(14.5, bold: true))
            }
            .foregroundColor(Theme.primary)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.surface2))
        }
        .buttonStyle(PressStyle())
    }
}

/// تراشهٔ قابلِ انتخاب (مثلِ FilterChip اندروید).
struct Chip: View {
    let text: String
    var on = false
    var icon: String?
    let action: () -> Void
    var body: some View {
        Button(action: { Haptic.tap(); action() }) {
            HStack(spacing: 4) {
                if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                else if let i = icon { Image(systemName: i).font(.system(size: 10, weight: .semibold)) }
                Text(text).font(Theme.font(12.5, bold: on)).lineLimit(1)
            }
            .foregroundColor(on ? .white : Theme.text)
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(Capsule().fill(on ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.surface)))
            .overlay(Capsule().stroke(on ? Color.clear : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(PressStyle())
    }
}

/// چیدنِ تراشه‌ها در چند خط (راست‌به‌چپ).
struct Flow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 340
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x + z.width > w, x > 0 { x = 0; y += row + spacing; row = 0 }
            x += z.width + spacing; row = max(row, z.height)
        }
        return CGSize(width: w, height: y + row)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, row: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x + z.width > b.maxX, x > b.minX { x = b.minX; y += row + spacing; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(z))
            x += z.width + spacing; row = max(row, z.height)
        }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(Theme.font(14.5, bold: true)).foregroundColor(Theme.text) }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            Theme.bg
            Circle().fill(Theme.gradA.opacity(0.16)).frame(width: 340).blur(radius: 90).offset(x: -150, y: -330)
            Circle().fill(Theme.gradC.opacity(0.10)).frame(width: 300).blur(radius: 90).offset(x: 170, y: -200)
        }
        .ignoresSafeArea()
    }
}

struct Toast: View {
    let text: String
    var body: some View {
        Text(text).font(Theme.font(13.5, bold: true)).foregroundColor(.white)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(Capsule().fill(Color.black.opacity(0.82)))
            .shadow(radius: 8)
    }
}

struct EmptyState: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 42, weight: .light)).foregroundStyle(Theme.gradient)
            Text(text).font(Theme.font(14)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 60)
    }
}

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

/// متنِ انگلیسی داخلِ رابطِ راست‌به‌چپ: چپ‌چین و فونتِ سیستم.
struct EnglishText: View {
    let text: String
    var size: CGFloat = 15
    var color: Color = Theme.text
    var body: some View {
        Text(text).font(.system(size: size)).foregroundColor(color)
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, .leftToRight)
            .textSelection(.enabled)
    }
}
