import Foundation
import CryptoKit
import UIKit

/// رایگان/پولی بودنِ پل از سرور (pol.rahadata.ir/plan) خوانده می‌شود؛ پولی‌کردن فقط با کانفیگِ سرور، بدونِ نسخهٔ تازه.
/// پرداخت در Safari از «رها پرداخت»؛ بعد از برگشت، اعتبار دوباره پرسیده می‌شود.
struct PlanInfo: Codable, Equatable {
    var paid: Bool
    var price_toman: Int
    var days: Int
    var title: String?
    var licensed: Bool
    var until: Int
    var can_buy: Bool
}

final class PlanService: ObservableObject {
    static let shared = PlanService()
    @Published private(set) var plan: PlanInfo?
    @Published var buying = false
    @Published var error: String?

    private let base = "https://pol.rahadata.ir"
    private let cacheKey = "polPlanCache"

    /// شناسهٔ ثابتِ این آیفون (از کلیدِ ایستای پل در Keychain؛ اطلاعاتِ شخصی ندارد)
    lazy var deviceId: String = {
        let pub = PairStore.clientKey().publicKey.rawRepresentation
        return SHA256.hash(data: pub).map { String(format: "%02x", $0) }.joined().prefix(32).description
    }()

    init() {
        if let d = UserDefaults.standard.data(forKey: cacheKey), let p = try? JSONDecoder().decode(PlanInfo.self, from: d) { plan = p }
    }

    /// قفل فقط وقتی که سرور صریحاً «پولی و بدونِ اعتبار» گفته باشد؛ خطای شبکه هرگز قفل نمی‌کند
    var locked: Bool {
        guard let p = plan, p.paid else { return false }
        if p.licensed { return p.until > 0 && Double(p.until) < Date().timeIntervalSince1970 }
        return true
    }

    func refresh() {
        guard let u = URL(string: "\(base)/plan?dev=\(deviceId)") else { return }
        var r = URLRequest(url: u); r.cachePolicy = .reloadIgnoringLocalCacheData; r.timeoutInterval = 15
        URLSession.shared.dataTask(with: r) { [weak self] d, resp, _ in
            guard let self, let d, (resp as? HTTPURLResponse)?.statusCode == 200,
                  let p = try? JSONDecoder().decode(PlanInfo.self, from: d) else { return }
            DispatchQueue.main.async {
                self.plan = p
                UserDefaults.standard.set(d, forKey: self.cacheKey)
            }
        }.resume()
    }

    func buy() {
        error = nil; buying = true
        guard let u = URL(string: "\(base)/plan/buy") else { return }
        var r = URLRequest(url: u); r.httpMethod = "POST"; r.timeoutInterval = 20
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["dev": deviceId])
        URLSession.shared.dataTask(with: r) { [weak self] d, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.buying = false
                if let d, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   let s = o["pay_url"] as? String, let url = URL(string: s) {
                    UIApplication.shared.open(url)
                } else {
                    self.error = "Payment isn't available right now. Please try again later."
                }
            }
        }.resume()
    }
}
