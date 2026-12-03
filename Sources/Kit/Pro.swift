// Raha Tools kit — paid subscription through Raha Pay (source: /home/rasta/raha-tools/ios-kit/Pro.swift).
// Server: GET /v1/sub/plans, POST /v1/sub/buy?plan=, GET /v1/sub/order/{id}, GET /v1/sub/status (raha-tools).
// The device id (Keychain) is the account, so a reinstall keeps the subscription.
// Setup once: Pro.shared.scheme = "<url scheme registered in Info.plist>"; trialDays optional (local free trial).
import AuthenticationServices
import SwiftUI

struct ProPlan: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let days: Int
    let toman: Int
    let badge: String?
}

struct ProStatus: Codable, Equatable {
    let active: Bool
    let until: Int
    let plan: String?
    let days_left: Int?
}

@MainActor
final class Pro: ObservableObject {
    static let shared = Pro()
    var scheme = "rahapay"
    /// Free trial counted from first launch (0 = none). Server subscription always wins.
    var trialDays = 0
    @Published private(set) var status: ProStatus?
    @Published var plans: [ProPlan] = []
    @Published var busy = false
    @Published var message: String?
    @Published var showPaywall = false
    private let d = UserDefaults.standard

    init() {
        if let data = d.data(forKey: "pro.status"), let s = try? JSONDecoder().decode(ProStatus.self, from: data) { status = s }
        if d.object(forKey: "pro.firstRun") == nil { d.set(Date().timeIntervalSince1970, forKey: "pro.firstRun") }
    }

    var trialLeft: Int {
        guard trialDays > 0 else { return 0 }
        let used = (Date().timeIntervalSince1970 - d.double(forKey: "pro.firstRun")) / 86400
        return max(0, trialDays - Int(used))
    }
    var subscribed: Bool { (status?.active ?? false) && (status?.until ?? 0) > Int(Date().timeIntervalSince1970) }
    var isPro: Bool { Kit.demo ? ProcessInfo.processInfo.arguments.contains("-pro") : (subscribed || trialLeft > 0) }

    /// Use before a premium action: returns true if allowed, otherwise opens the paywall.
    func gate() -> Bool {
        if isPro { return true }
        Haptics.tap(); showPaywall = true; return false
    }

    func refresh() async {
        guard !Kit.demo else {
            plans = [ProPlan(id: "m1", title: "یک ماهه", days: 31, toman: 99000, badge: nil), ProPlan(id: "m3", title: "سه ماهه", days: 92, toman: 199000, badge: "محبوب"),
                     ProPlan(id: "m6", title: "شش ماهه", days: 183, toman: 299000, badge: nil), ProPlan(id: "y1", title: "یک ساله", days: 366, toman: 449000, badge: "به‌صرفه‌ترین")]
            return
        }
        if let r = try? await ToolsApi.get("/v1/sub/plans", as: PlansResp.self) {
            plans = r.plans
            if let s = r.status { save(s) }
        }
        if let id = d.string(forKey: "pro.pendingOrder") { await check(id, tries: 1) }
    }

    func buy(_ plan: ProPlan) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            let data = try await ToolsApi.data("/v1/sub/buy", ["plan": plan.id], method: "POST")
            let r = try JSONDecoder().decode(BuyResp.self, from: data)
            guard let s = r.pay_url, let url = URL(string: s) else { message = "لینک پرداخت دریافت نشد."; return }
            d.set(r.order_id, forKey: "pro.pendingOrder")
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                ProPay.shared.open(url, scheme: scheme) { _ in c.resume() }
            }
            await check(r.order_id, tries: 6)
        } catch {
            message = (error as? ApiError)?.message ?? "پرداخت شروع نشد. اینترنت را بررسی کنید."
        }
    }

    func check(_ id: String, tries: Int) async {
        for i in 0..<max(1, tries) {
            if i > 0 { try? await Task.sleep(nanoseconds: 2_500_000_000) }
            guard let r = try? await ToolsApi.get("/v1/sub/order/\(id)", as: OrderResp.self) else { continue }
            if r.paid {
                d.removeObject(forKey: "pro.pendingOrder"); save(r.sub); Haptics.success()
                message = "اشتراک فعال شد. ممنون که همراه ما هستید!"; showPaywall = false; return
            }
            if r.status != "pending" {
                d.removeObject(forKey: "pro.pendingOrder")
                message = "پرداخت انجام نشد. اگر مبلغی کم شده، حداکثر تا ۷۲ ساعت به حسابتان برمی‌گردد."; return
            }
        }
        message = "پرداخت هنوز تأیید نشده؛ چند لحظه بعد دوباره برنامه را باز کنید."
    }

    private func save(_ s: ProStatus) {
        status = s
        if let data = try? JSONEncoder().encode(s) { d.set(data, forKey: "pro.status") }
    }

    private struct PlansResp: Decodable { let plans: [ProPlan]; let status: ProStatus? }
    private struct BuyResp: Decodable { let order_id: String; let pay_url: String? }
    private struct OrderResp: Decodable { let status: String; let paid: Bool; let sub: ProStatus }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

final class ProPay: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = ProPay()
    private var session: ASWebAuthenticationSession?
    func open(_ url: URL, scheme: String, done: @escaping (URL?) -> Void) {
        let s = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { cb, _ in DispatchQueue.main.async { done(cb) } }
        s.presentationContextProvider = self
        s.prefersEphemeralWebBrowserSession = false
        session = s
        s.start()
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first ?? ASPresentationAnchor()
    }
}

/// Paywall sheet. `features` = what the subscription unlocks (title, SF symbol).
struct PaywallView: View {
    @ObservedObject var pro = Pro.shared
    let title: String
    let subtitle: String
    let features: [(String, String)]
    var accent: Color = Kit.accent
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "crown.fill").font(.system(size: 44)).foregroundStyle(LinearGradient(colors: [.yellow, .orange], startPoint: .top, endPoint: .bottom))
                        .padding(.top, 8)
                    Text(title).font(Fa.font(24, bold: true)).multilineTextAlignment(.center)
                    Text(subtitle).font(Fa.font(14)).foregroundColor(.secondary).multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(features.enumerated()), id: \.offset) { _, f in
                            HStack(spacing: 10) {
                                Image(systemName: f.1).foregroundColor(accent).frame(width: 26)
                                Text(f.0).font(Fa.font(14))
                                Spacer()
                            }
                        }
                    }
                    .padding(16).background(RoundedRectangle(cornerRadius: 18).fill(accent.opacity(0.08)))
                    if pro.subscribed, let s = pro.status {
                        Label("اشتراک شما فعال است · " + Fa.num(s.days_left ?? 0) + " روز باقی‌مانده", systemImage: "checkmark.seal.fill")
                            .font(Fa.font(14, bold: true)).foregroundColor(.green)
                    }
                    if pro.plans.isEmpty {
                        ProgressView().padding()
                    }
                    ForEach(pro.plans) { p in planRow(p) }
                    if let m = pro.message { Text(m).font(Fa.font(13)).foregroundColor(.secondary).multilineTextAlignment(.center) }
                    Button {
                        guard let p = pro.plans.first(where: { $0.id == (selected ?? pro.plans.first?.id) }) else { return }
                        Task { await pro.buy(p) }
                    } label: {
                        HStack { if pro.busy { ProgressView().tint(.white) }; Text(pro.subscribed ? "تمدید اشتراک" : "پرداخت و فعال‌سازی").font(Fa.font(16, bold: true)) }
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(RoundedRectangle(cornerRadius: 16).fill(accent)).foregroundColor(.white)
                    }
                    .disabled(pro.busy || pro.plans.isEmpty)
                    Text("پرداخت امن با همهٔ کارت‌های بانکی از درگاه شاپرک (رها پرداخت). اشتراک خودکار تمدید نمی‌شود.")
                        .font(Fa.font(11.5)).foregroundColor(.secondary).multilineTextAlignment(.center)
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("بستن") { dismiss() }.font(Fa.font(15)) } }
            .task { await pro.refresh(); if selected == nil { selected = pro.plans.first(where: { $0.badge != nil })?.id ?? pro.plans.first?.id } }
        }
    }

    private func planRow(_ p: ProPlan) -> some View {
        let on = (selected ?? "") == p.id
        let perMonth = Double(p.toman) / max(1, Double(p.days) / 30.4)
        return Button { selected = p.id; Haptics.tap() } label: {
            HStack {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundColor(on ? accent : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(p.title).font(Fa.font(15.5, bold: true))
                        if let b = p.badge { Text(b).font(Fa.font(10.5, bold: true)).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Color.orange)).foregroundColor(.white) }
                    }
                    if p.days > 40 { Text("ماهی " + Fa.toman((perMonth / 1000).rounded() * 1000)).font(Fa.font(11.5)).foregroundColor(.secondary) }
                }
                Spacer()
                Text(Fa.toman(Double(p.toman))).font(Fa.font(15, bold: true))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).stroke(on ? accent : Color.gray.opacity(0.3), lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
