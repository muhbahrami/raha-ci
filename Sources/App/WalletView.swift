import AuthenticationServices
import SwiftUI

/// پرداخت با «رها پرداخت»: بک‌اند سفارش می‌سازد؛ اپ فقط صفحهٔ درگاه را باز می‌کند و پس از بازگشت
/// (rahatarjome://pay?order_id=…) نتیجه را از بک‌اند می‌پرسد. هیچ کلیدی در اپ نیست.
enum Pay {
    static let scheme = "rahatarjome"
    static let didReturn = Notification.Name("TarjomePayReturn")

    static func orderId(from url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "order_id" }?.value
    }
}

final class PayLauncher: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = PayLauncher()
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL, done: @escaping (URL?) -> Void) {
        let s = ASWebAuthenticationSession(url: url, callbackURLScheme: Pay.scheme) { cb, _ in
            DispatchQueue.main.async { done(cb) }
        }
        s.presentationContextProvider = self
        s.prefersEphemeralWebBrowserSession = false
        session = s
        s.start()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }.first
            ?? ASPresentationAnchor()
    }
}

struct WalletView: View {
    @EnvironmentObject private var app: AppModel
    @State private var busy: String?
    @State private var result: (ok: Bool, text: String)?
    @State private var lines: [WalletLine] = []
    @State private var pendingOrder: String?

    private let kinds: [(String, String, String)] = [
        ("text", "character.bubble.fill", "ترجمهٔ یک متنِ کوتاه (متنِ بلندتر به‌نسبتِ طول)"),
        ("photo", "camera.fill", "ترجمهٔ یک عکس (منو، تابلو، برگه)"),
        ("voice", "mic.fill", "ترجمهٔ یک گفتهٔ صوتی"),
        ("doc", "doc.richtext.fill", "ترجمهٔ هر صفحه از یک سند"),
        ("ask", "questionmark.bubble.fill", "یک پرسش از ترجمه‌یار"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                balanceCard
                if let r = result { resultBanner(r) }
                SectionTitle(text: "شارژِ کیف‌پول")
                VStack(spacing: 10) {
                    ForEach(Array(app.wallet.packages.enumerated()), id: \.offset) { i, p in pack(p, popular: i == 1) }
                }
                pricesCard
                howItWorks
                if !lines.isEmpty { historySection }
            }
            .padding(16).padding(.bottom, 20)
        }
        .background(Backdrop())
        .navigationTitle("کیف‌پول").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .onReceive(NotificationCenter.default.publisher(for: Pay.didReturn)) { n in
            if let u = n.object as? URL, let id = Pay.orderId(from: u) { Task { await confirm(id) } }
        }
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("موجودی").font(Theme.font(13.5)).opacity(0.9)
                Spacer()
                Image(systemName: "wallet.pass.fill").font(.system(size: 18))
            }
            Text(Fmt.toman(rial: app.wallet.balance)).font(Theme.font(32, bold: true))
            HStack(spacing: 6) {
                Image(systemName: app.wallet.freeAvailable ? "gift.fill" : "bolt.fill").font(.system(size: 12))
                Text(app.wallet.freeAvailable ? "اولین کارِ هوش مصنوعی رایگان است" : "پرداخت به‌اندازهٔ مصرف — بدونِ اشتراک")
                    .font(Theme.font(12.5, bold: true))
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.22)))
        }
        .foregroundColor(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.gradient)
                Circle().fill(Color.white.opacity(0.12)).frame(width: 200).offset(x: 140, y: -60)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        )
        .shadow(color: Theme.gradC.opacity(0.3), radius: 20, x: 0, y: 10)
    }

    private func pack(_ p: (id: String, title: String, rial: Int), popular: Bool) -> some View {
        Button { buy(p.id) } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill").font(.system(size: 26)).foregroundStyle(Theme.gradient)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Fmt.toman(rial: p.rial)).font(Theme.font(17, bold: true)).foregroundColor(Theme.text)
                    if let r = app.wallet.estimates["text"], r > 0 {
                        Text("≈ " + Fmt.num(max(1, p.rial / r)) + " ترجمهٔ متنِ کوتاه یا بیشتر")
                            .font(Theme.font(11.5)).foregroundColor(Theme.muted)
                    }
                }
                Spacer()
                if busy == p.id { ProgressView() }
                else if popular {
                    Text("محبوب").font(Theme.font(10.5, bold: true)).foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Theme.gradC))
                }
            }
            .card(radius: 18, padding: 14)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(popular ? Theme.primary.opacity(0.6) : .clear, lineWidth: 1.4))
        }
        .buttonStyle(PressStyle())
        .disabled(busy != nil)
    }

    private var pricesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "هزینهٔ هر کار (سقف)")
            ForEach(Array(kinds.enumerated()), id: \.offset) { _, k in
                HStack(spacing: 10) {
                    Image(systemName: k.1).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.gradient).frame(width: 22)
                    Text(k.2).font(Theme.font(13)).foregroundColor(Theme.text)
                    Spacer()
                    Text(app.wallet.estimates[k.0].map { Fmt.toman(rial: $0) } ?? "—").font(Theme.font(12.5, bold: true)).foregroundColor(Theme.primary)
                }
            }
            Text("تاریخچهٔ ترجمه‌ها، کپی، اشتراک و خروجیِ PDF رایگان‌اند. سقف فقط برآورد است و همیشه هزینهٔ واقعی (معمولاً کمتر) کم می‌شود.")
                .font(Theme.font(11.5)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("creditcard.fill", "پرداختِ امن با درگاهِ شاپرک؛ هیچ اطلاعاتِ کارتی در اپ نمی‌ماند.")
            row("arrow.uturn.backward.circle.fill", "اگر کاری ناموفق شود، کلِ مبلغ به کیف‌پول برمی‌گردد.")
            row("checkmark.shield.fill", "اعتبار منقضی نمی‌شود و اشتراک یا کسرِ خودکار ندارد.")
        }
        .card()
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.gradient).frame(width: 22)
            Text(text).font(Theme.font(13)).foregroundColor(Theme.text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "تاریخچه")
            VStack(spacing: 0) {
                ForEach(Array(lines.prefix(30).enumerated()), id: \.offset) { i, l in
                    HStack(spacing: 12) {
                        Image(systemName: l.rial >= 0 ? "arrow.down.circle.fill" : "minus.circle.fill")
                            .font(.system(size: 20)).foregroundColor(l.rial >= 0 ? Theme.success : Theme.primary).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.note.isEmpty ? (l.rial >= 0 ? "شارژ" : "مصرف") : l.note).font(Theme.font(13.5, bold: true)).foregroundColor(Theme.text)
                            if let at = l.at { Text(Fmt.jalali(at)).font(Theme.font(11)).foregroundColor(Theme.muted) }
                        }
                        Spacer()
                        Text(Fmt.num(abs(l.rial) / 10) + " تومان").font(Theme.font(13, bold: true))
                            .foregroundColor(l.rial >= 0 ? Theme.success : Theme.text)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    if i < min(lines.count, 30) - 1 { Divider().padding(.leading, 50) }
                }
            }
            .card(radius: 20, padding: 4)
        }
    }

    private func resultBanner(_ r: (ok: Bool, text: String)) -> some View {
        HStack(spacing: 10) {
            Image(systemName: r.ok ? "checkmark.seal.fill" : "info.circle.fill").font(.system(size: 20))
                .foregroundColor(r.ok ? Theme.success : Theme.warnText)
            Text(r.text).font(Theme.font(13.5, bold: true)).foregroundColor(r.ok ? Theme.text : Theme.warnText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(r.ok ? Theme.success.opacity(0.12) : Theme.warnBg))
    }

    private func load() async {
        await app.refreshWallet()
        if Demo.on { lines = Demo.walletLines; return }
        lines = (try? await Api.shared.walletHistory()) ?? []
    }

    private func buy(_ id: String) {
        guard !Demo.on else { return }
        Haptic.tap()
        busy = id
        result = nil
        Task {
            do {
                let o = try await Api.shared.topup(package: id)
                pendingOrder = o.order
                PayLauncher.shared.open(o.url) { cb in
                    Task { await confirm(cb.flatMap(Pay.orderId) ?? o.order) }
                }
            } catch {
                busy = nil
                result = (false, errorText(error))
            }
        }
    }

    /// تصمیم با بک‌اند است (استعلامِ سرور‌به‌سرور از رها پرداخت)، نه با لینکِ بازگشت.
    private func confirm(_ id: String) async {
        guard pendingOrder == id || pendingOrder == nil else { return }
        busy = busy ?? "confirm"
        defer { busy = nil; pendingOrder = nil }
        for i in 0..<8 {
            if let o = try? await Api.shared.order(id) {
                app.wallet.balance = o.balance
                if o.status == "paid" {
                    Haptic.success()
                    withAnimation(.spring()) { result = (true, "پرداخت انجام شد و کیف‌پول شارژ شد.") }
                    await load()
                    return
                }
                if o.status == "failed" || o.status == "expired" || o.status == "canceled" {
                    Haptic.error()
                    withAnimation { result = (false, "پرداخت انجام نشد. اگر مبلغی از حسابت کم شده، بانک حداکثر تا ۷۲ ساعت برمی‌گرداند.") }
                    return
                }
            }
            try? await Task.sleep(nanoseconds: UInt64(1_000_000_000 + i * 500_000_000))
        }
        withAnimation { result = (false, "نتیجهٔ پرداخت هنوز نرسیده؛ اگر پرداخت کرده‌ای، چند دقیقهٔ دیگر موجودی به‌روز می‌شود.") }
    }
}
