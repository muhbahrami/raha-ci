import Foundation

enum Demo {
    static var mode: String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-shot"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    static var on: Bool { mode != nil }
    static var open: Calc? { mode.flatMap { Calc(rawValue: $0) } }
    static let rates: [RateItem] = [
        RateItem(key: "price_dollar_rl", title: "دلار آمریکا", group: "currency", usd: false, price: 1_034_500),
        RateItem(key: "price_eur", title: "یورو", group: "currency", usd: false, price: 1_198_200),
        RateItem(key: "price_aed", title: "درهم امارات", group: "currency", usd: false, price: 281_700),
        RateItem(key: "price_try", title: "لیر ترکیه", group: "currency", usd: false, price: 24_350),
        RateItem(key: "sekee", title: "سکه امامی", group: "coin", usd: false, price: 1_085_000_000),
        RateItem(key: "sekeb", title: "سکه بهار آزادی", group: "coin", usd: false, price: 1_032_000_000),
        RateItem(key: "nim", title: "نیم سکه", group: "coin", usd: false, price: 598_000_000),
        RateItem(key: "rob", title: "ربع سکه", group: "coin", usd: false, price: 352_000_000),
        RateItem(key: "gerami", title: "سکه گرمی", group: "coin", usd: false, price: 178_000_000),
        RateItem(key: "geram18", title: "طلای ۱۸", group: "gold", usd: false, price: 104_800_000),
        RateItem(key: "geram24", title: "طلای ۲۴", group: "gold", usd: false, price: 139_700_000),
        RateItem(key: "silver_999", title: "نقره", group: "gold", usd: false, price: 1_520_000),
    ]
}
