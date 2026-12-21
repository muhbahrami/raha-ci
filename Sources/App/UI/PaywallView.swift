import SwiftUI

/// صفحهٔ اشتراک — فقط وقتی سرور پل را پولی کرده و این آیفون اعتبار ندارد
struct PaywallView: View {
    @ObservedObject var plan = PlanService.shared
    @Environment(\.scenePhase) private var phase

    private var price: String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: plan.plan?.price_toman ?? 0)) ?? "\(plan.plan?.price_toman ?? 0)"
    }
    private var period: String {
        let d = plan.plan?.days ?? 30
        return d == 30 ? "month" : d == 365 ? "year" : "\(d) days"
    }

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "iphone.radiowaves.left.and.right").font(.system(size: 64, weight: .light)).foregroundColor(.accentColor)
            Text("Pol Subscription").font(.system(size: 30, weight: .bold))
            Text("Calls, texts and codes of your main phone — on this iPhone.").font(.system(size: 17)).foregroundColor(.iosSecondary)
                .multilineTextAlignment(.center).padding(.horizontal, 32)
            VStack(alignment: .leading, spacing: 10) {
                feature("phone.fill", "Make and answer calls with your main number")
                feature("message.fill", "Send and receive text messages")
                feature("number", "Run carrier codes (USSD)")
                feature("lock.fill", "End-to-end encrypted")
            }.padding(.top, 8)
            Spacer()
            if let e = plan.error { Text(e).font(.system(size: 14)).foregroundColor(.iosRed) }
            if plan.plan?.can_buy == true {
                Button { plan.buy() } label: {
                    Group {
                        if plan.buying { ProgressView().tint(.white) }
                        else { Text("Subscribe — \(price) Toman / \(period)").font(.system(size: 17, weight: .semibold)) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor)).foregroundColor(.white)
                }.padding(.horizontal, 24).disabled(plan.buying)
            } else {
                Text("Subscriptions open soon.").font(.system(size: 15)).foregroundColor(.iosSecondary)
            }
            Button("Restore Purchase") { plan.refresh() }.font(.system(size: 15)).padding(.bottom, 24)
        }
        .background(Color.white.ignoresSafeArea())
        .onChange(of: phase) { p in if p == .active { plan.refresh() } }
    }

    private func feature(_ icon: String, _ t: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).frame(width: 24).foregroundColor(.accentColor)
            Text(t).font(.system(size: 16))
        }
    }
}
