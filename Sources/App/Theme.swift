import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
    static func dyn(_ l: UInt32, _ d: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: d)) : UIColor(Color(hex: l)) })
    }
}

/// برندِ حساب‌یار
enum Theme {
    static let primary = Color.dyn(0x059669, 0x34D399)
    static let gradA = Color(hex: 0x10B981)
    static let gradB = Color(hex: 0x059669)
    static let gradC = Color(hex: 0x064E3B)
    static let bg = Color.dyn(0xF6F5F3, 0x0E0E10)
    static let surface = Color.dyn(0xFFFFFF, 0x1A1A1D)
    static let surface2 = Color.dyn(0xD1FAE5, 0x0F2A22)
    static let stroke = Color.dyn(0xE7E2DC, 0x2E2E33)
    static let text = Color.dyn(0x1C1917, 0xF2EFEC)
    static let muted = Color.dyn(0x6B625B, 0xA39C95)
    static let danger = Color.dyn(0xDC2626, 0xF87171)
    static let gradient = LinearGradient(colors: [gradA, gradB, gradC], startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct Card: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(padding)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.stroke, lineWidth: 0.6))
    }
}

extension View {
    func card(_ padding: CGFloat = 16) -> some View { modifier(Card(padding: padding)) }
    func rtl() -> some View { environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "fa_IR")) }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1).opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct BigButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); action() } label: {
            Label(title, systemImage: icon).font(Fa.font(16, bold: true)).foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Theme.gradient))
        }.buttonStyle(Press())
    }
}

struct ActionTile: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); action() } label: {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold))
                Text(title).font(Fa.font(12, bold: true)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundColor(Theme.primary)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface2))
        }.buttonStyle(Press())
    }
}
