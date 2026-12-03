// Raha Tools kit — ad banner (source: /home/rasta/raha-tools/ios-kit/AdBanner.swift).
// Banners come from our own ad server (GET /tools/v1/ads?app=…&placement=…; managed with the admin API), so no
// third-party SDK is needed and nothing is blocked in Iran. Two kinds:
//   image: a picture (recommended 1200×300, ratio 4:1) — the whole banner is tappable
//   text : title + text + optional CTA on a colour background (no image needed)
// Views are counted once per banner per screen appearance, clicks on tap. Nothing shows when there is no banner.
import SwiftUI

struct AdItem: Codable, Identifiable, Equatable {
    let id: String
    let kind: String?
    let image: String?
    let title: String?
    let text: String?
    let cta: String?
    let link: String?
    let bg: String?
    let fg: String?
    let icon: String?
    let weight: Int?
}

struct AdsResponse: Codable, Equatable {
    let enabled: Bool
    let banners: [AdItem]
    let rotate_seconds: Int?
}

private extension Color {
    init?(hexString: String?) {
        guard var s = hexString?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// Drop anywhere: `AdBanner(placement: "home")`. Height adapts; renders nothing when no banner is active.
struct AdBanner: View {
    var placement: String = "home"
    var corner: CGFloat = 16
    @State private var ads: [AdItem] = []
    @State private var index = 0
    @State private var rotate = 12
    @State private var seen = Set<String>()
    @State private var timer: Timer?

    var body: some View {
        Group {
            if let ad = ads.indices.contains(index) ? ads[index] : nil {
                Button { open(ad) } label: { AdCard(ad: ad, corner: corner) }
                    .buttonStyle(.plain)
                    .transition(.opacity)
                    .id(ad.id)
                    .onAppear { markSeen(ad) }
            }
        }
        .animation(.easeInOut(duration: 0.35), value: index)
        .task { await load() }
        .onDisappear { timer?.invalidate(); timer = nil }
    }

    private func load() async {
        if Kit.demo { return }
        let r: AdsResponse? = (try? await ToolsApi.get("/v1/ads", ["placement": placement], as: AdsResponse.self))
        guard let r, r.enabled else { ads = []; return }
        // weighted shuffle: a banner with weight 3 appears ~3× as often
        var pool: [AdItem] = []
        for b in r.banners { pool += Array(repeating: b, count: max(1, min(b.weight ?? 1, 10))) }
        var order: [AdItem] = []
        for b in pool.shuffled() where !order.contains(where: { $0.id == b.id }) { order.append(b) }
        ads = order
        index = 0
        rotate = max(5, r.rotate_seconds ?? 12)
        timer?.invalidate()
        if ads.count > 1 {
            timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(rotate), repeats: true) { _ in
                Task { @MainActor in index = (index + 1) % max(ads.count, 1) }
            }
        }
    }

    private func markSeen(_ ad: AdItem) {
        guard !seen.contains(ad.id) else { return }
        seen.insert(ad.id)
        ToolsApi.ping("/v1/ads/\(ad.id)/view")
    }

    private func open(_ ad: AdItem) {
        ToolsApi.ping("/v1/ads/\(ad.id)/click")
        if let l = ad.link, let u = URL(string: l) { UIApplication.shared.open(u) }
    }
}

private struct AdCard: View {
    let ad: AdItem
    let corner: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            if ad.kind == "image", let s = ad.image, let u = URL(string: s) {
                AsyncImage(url: u) { ph in
                    switch ph {
                    case .success(let img): img.resizable().scaledToFill()
                    default: Rectangle().fill(Color.gray.opacity(0.12))
                    }
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(4, contentMode: .fit)
                .clipped()
            } else {
                textCard
            }
            Text("تبلیغ").font(Fa.font(9.5, bold: true)).padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.black.opacity(0.35))).foregroundColor(.white).padding(6)
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityLabel("تبلیغ: " + (ad.title ?? ""))
    }

    private var textCard: some View {
        let bg = Color(hexString: ad.bg) ?? Kit.accent
        let fg = Color(hexString: ad.fg) ?? .white
        return HStack(spacing: 12) {
            if let icon = ad.icon, !icon.isEmpty {
                Image(systemName: icon).font(.system(size: 26, weight: .semibold)).foregroundColor(fg)
                    .frame(width: 46, height: 46).background(Circle().fill(fg.opacity(0.15)))
            }
            VStack(alignment: .leading, spacing: 3) {
                if let t = ad.title { Text(t).font(Fa.font(15, bold: true)).lineLimit(1) }
                if let t = ad.text { Text(t).font(Fa.font(12)).lineLimit(2).opacity(0.92) }
            }
            .foregroundColor(fg)
            Spacer(minLength: 4)
            if let c = ad.cta, !c.isEmpty {
                Text(c).font(Fa.font(12.5, bold: true)).padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(fg)).foregroundColor(bg)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 14).padding(.top, 6)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background(LinearGradient(colors: [bg, bg.opacity(0.82)], startPoint: .leading, endPoint: .trailing))
    }
}
