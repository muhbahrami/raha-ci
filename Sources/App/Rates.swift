import SwiftUI

struct RateItem: Codable {
    let key: String
    let title: String
    let group: String
    let usd: Bool
    let price: Double
}

struct RatesResp: Codable {
    let items: [RateItem]
    let updated: Double?
}

/// نرخِ روز (ریال) از سرورِ رها؛ آخرین نرخ روی گوشی هم می‌ماند تا بدونِ اینترنت هم کار کند.
@MainActor
final class Rates: ObservableObject {
    static let shared = Rates()
    @Published var items: [RateItem] = []
    @Published var at: Date?
    @Published var failed = false
    private var loading = false

    init() {
        if Demo.on { items = Demo.rates; at = Date(); return }
        if let d = UserDefaults.standard.data(forKey: "rates"), let r = try? JSONDecoder().decode(RatesResp.self, from: d) {
            items = r.items; at = UserDefaults.standard.object(forKey: "rates.at") as? Date
        }
    }

    func load() async {
        guard !Demo.on, !loading, at.map({ Date().timeIntervalSince($0) > 300 }) ?? true else { return }
        loading = true; defer { loading = false }
        do {
            let d = try await ToolsApi.data("/v1/rates")
            let r = try JSONDecoder().decode(RatesResp.self, from: d)
            items = r.items; at = Date(); failed = false
            UserDefaults.standard.set(d, forKey: "rates"); UserDefaults.standard.set(at, forKey: "rates.at")
        } catch { failed = true }
    }

    /// قیمت به تومان
    func toman(_ key: String) -> Double? { items.first { $0.key == key && !$0.usd }.map { $0.price / 10 } }
    func title(_ key: String) -> String? { items.first { $0.key == key }?.title }
    var currencies: [RateItem] { items.filter { $0.group == "currency" } }
}

struct RatesStatus: View {
    @StateObject private var r = Rates.shared
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: r.failed ? "wifi.exclamationmark" : "clock").font(.system(size: 12))
            Text(r.at.map { (r.failed ? "آخرین نرخِ ذخیره‌شده · " : "نرخِ روز · ") + Fa.ago($0) } ?? (r.failed ? "نرخ دریافت نشد؛ اینترنت را بررسی کن" : "در حالِ دریافتِ نرخ…"))
                .font(Fa.font(12))
            Spacer()
        }.foregroundColor(r.failed ? Theme.danger : Theme.muted)
    }
}
