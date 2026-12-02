import SwiftUI

struct Pill: View {
    let text: String
    var icon: String?
    var tint: Color = Theme.primary
    var body: some View {
        HStack(spacing: 4) {
            if let i = icon { Image(systemName: i).font(.system(size: 10, weight: .bold)) }
            Text(text).font(Theme.font(11.5, bold: true)).lineLimit(1)
        }
        .foregroundColor(tint)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(0.12)))
    }
}

/// انتظار با نکته‌های چرخان تا پاسخ برسد.
struct ThinkingCard: View {
    let title: String
    @State private var i = 0
    private let tips = ["متن را با دقت می‌خوانم…", "نیم‌فاصله‌ها و علامت‌ها را درست می‌کنم…", "جمله‌ها را روان می‌کنم…",
                        "لحن را یکدست می‌کنم…", "دوباره بازبینی می‌کنم…"]
    private let timer = Timer.publish(every: 3.2, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(spacing: 14) {
            ProgressView().scaleEffect(1.2)
            Text(title).font(Theme.font(15, bold: true)).foregroundColor(Theme.text)
            Text(tips[i % tips.count]).font(Theme.font(13)).foregroundColor(Theme.muted).id(i).transition(.opacity)
            Text("معمولاً ۵ تا ۳۰ ثانیه طول می‌کشد.").font(Theme.font(11.5)).foregroundColor(Theme.muted.opacity(0.8))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
        .card()
        .onReceive(timer) { _ in withAnimation { i += 1 } }
    }
}

struct InfoBlock<Content: View>: View {
    let title: String
    let icon: String
    var tint: Color = Theme.primary
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(Theme.font(14.5, bold: true)).foregroundColor(tint)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct Bullets: View {
    let items: [String]
    var color: Color = Theme.primary
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, t in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(color).frame(width: 6, height: 6).padding(.top, 8)
                    Text(t).font(Theme.font(13.5)).foregroundColor(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
