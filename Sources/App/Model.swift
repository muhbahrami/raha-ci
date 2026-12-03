import SwiftUI
import UIKit

struct Dhikr: Codable, Identifiable, Hashable {
    let id: String
    let arabic: String
    let fa: String
    let target: Int

    static let builtin: [Dhikr] = [
        Dhikr(id: "salavat", arabic: "اللّهُمَّ صَلِّ عَلی مُحَمَّدٍ وَ آلِ مُحَمَّد", fa: "صلوات", target: 100),
        Dhikr(id: "subhan", arabic: "سُبْحانَ اللّه", fa: "پاک و منزه است خدا", target: 33),
        Dhikr(id: "hamd", arabic: "اَلْحَمْدُ لِلّه", fa: "ستایش از آنِ خداست", target: 33),
        Dhikr(id: "akbar", arabic: "اللّهُ اَکْبَر", fa: "خدا بزرگ‌تر است", target: 34),
        Dhikr(id: "tahlil", arabic: "لا اِلهَ اِلَّا اللّه", fa: "خدایی جز خدای یگانه نیست", target: 100),
        Dhikr(id: "istighfar", arabic: "اَسْتَغْفِرُ اللّهَ رَبّی وَ اَتوبُ اِلَیْه", fa: "استغفار", target: 70),
        Dhikr(id: "hawqala", arabic: "لا حَوْلَ وَ لا قُوَّةَ اِلَّا بِاللّه", fa: "هیچ نیرویی جز به یاری خدا نیست", target: 100),
        Dhikr(id: "subhan_bihamdih", arabic: "سُبْحانَ اللّهِ وَ بِحَمْدِه", fa: "پاک است خدا و ستایش او را", target: 100),
        Dhikr(id: "ya_ali", arabic: "یا عَلی", fa: "یا علی", target: 110),
    ]

    /// ذکرِ روزهای هفته (شنبه … جمعه)
    static let weekday: [Dhikr] = [
        Dhikr(id: "w_sat", arabic: "یا رَبَّ الْعالَمین", fa: "ذکرِ شنبه", target: 100),
        Dhikr(id: "w_sun", arabic: "یا ذَاالْجَلالِ وَ الْاِکْرام", fa: "ذکرِ یکشنبه", target: 100),
        Dhikr(id: "w_mon", arabic: "یا قاضِیَ الْحاجات", fa: "ذکرِ دوشنبه", target: 100),
        Dhikr(id: "w_tue", arabic: "یا اَرْحَمَ الرّاحِمین", fa: "ذکرِ سه‌شنبه", target: 100),
        Dhikr(id: "w_wed", arabic: "یا حَیُّ یا قَیّوم", fa: "ذکرِ چهارشنبه", target: 100),
        Dhikr(id: "w_thu", arabic: "لا اِلهَ اِلَّا اللّهُ الْمَلِکُ الْحَقُّ الْمُبین", fa: "ذکرِ پنجشنبه", target: 100),
        Dhikr(id: "w_fri", arabic: "اللّهُمَّ صَلِّ عَلی مُحَمَّدٍ وَ آلِ مُحَمَّدٍ وَ عَجِّلْ فَرَجَهُم", fa: "ذکرِ جمعه", target: 100),
    ]

    static var ofToday: Dhikr {
        let wd = Calendar(identifier: .gregorian).component(.weekday, from: Date())   // ۱ = یکشنبه … ۷ = شنبه
        return weekday[wd % 7]
    }
}

@MainActor
final class Tasbih: ObservableObject {
    static let shared = Tasbih()
    private let d = UserDefaults.standard

    @Published var custom: [Dhikr] = []
    @Published var current: Dhikr = Dhikr.builtin[0]
    @Published var count = 0
    @Published var rounds = 0
    @Published var fatemeh = false
    @Published var fatemehStep = 0
    @Published var daily: [String: Int] = [:]          // yyyy-MM-dd → تعداد
    @Published var perDhikr: [String: Int] = [:]
    @Published var haptic = UserDefaults.standard.object(forKey: "haptic") as? Bool ?? true { didSet { d.set(haptic, forKey: "haptic") } }
    @Published var keepAwake = UserDefaults.standard.bool(forKey: "awake") { didSet { d.set(keepAwake, forKey: "awake"); UIApplication.shared.isIdleTimerDisabled = keepAwake } }

    var all: [Dhikr] { Dhikr.builtin + Dhikr.weekday + custom }
    var target: Int { current.target }
    var progress: CGFloat { CGFloat(count) / CGFloat(max(1, target)) }

    private let light = UIImpactFeedbackGenerator(style: .light)
    private let done = UINotificationFeedbackGenerator()

    init() {
        if Demo.on { Demo.fill(self); return }
        if let x = d.data(forKey: "custom"), let v = try? JSONDecoder().decode([Dhikr].self, from: x) { custom = v }
        daily = d.dictionary(forKey: "daily") as? [String: Int] ?? [:]
        perDhikr = d.dictionary(forKey: "per") as? [String: Int] ?? [:]
        let cid = d.string(forKey: "current") ?? ""
        current = all.first { $0.id == cid } ?? Dhikr.builtin[0]
        count = d.integer(forKey: "count")
        rounds = d.integer(forKey: "rounds")
    }

    private func save() {
        d.set(count, forKey: "count"); d.set(rounds, forKey: "rounds"); d.set(current.id, forKey: "current")
        d.set(daily, forKey: "daily"); d.set(perDhikr, forKey: "per")
    }

    static func dayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    func tap() {
        count += 1
        daily[Self.dayKey(), default: 0] += 1
        perDhikr[current.id, default: 0] += 1
        Khatms.shared.counted()
        if count >= target {
            done.notificationOccurred(.success)
            if fatemeh {
                if fatemehStep < 2 { fatemehStep += 1; current = [Dhikr.builtin[3], Dhikr.builtin[2], Dhikr.builtin[1]][fatemehStep]; count = 0 }
                else { fatemeh = false; fatemehStep = 0; rounds += 1; count = 0 }
            } else { rounds += 1; count = 0 }
        } else if haptic { light.impactOccurred() }
        save()
    }

    func select(_ x: Dhikr) { fatemeh = false; current = x; count = 0; rounds = 0; save() }
    func reset() { count = 0; rounds = 0; if fatemeh { fatemehStep = 0; current = Dhikr.builtin[3] }; save() }
    func toggleFatemeh() {
        fatemeh.toggle(); fatemehStep = 0; count = 0; rounds = 0
        current = fatemeh ? Dhikr.builtin[3] : Dhikr.builtin[0]
        save()
    }
    func addCustom(_ text: String, target: Int) {
        custom.append(Dhikr(id: "c" + UUID().uuidString.prefix(8), arabic: text, fa: "ذکرِ دلخواه", target: target))
        if let x = try? JSONEncoder().encode(custom) { d.set(x, forKey: "custom") }
    }
    func removeCustom(_ idx: IndexSet) {
        let base = Dhikr.builtin.count + Dhikr.weekday.count
        let ids = idx.filter { $0 >= base }.map { all[$0].id }
        custom.removeAll { ids.contains($0.id) }
        if let x = try? JSONEncoder().encode(custom) { d.set(x, forKey: "custom") }
    }

    var todayTotal: Int { daily[Self.dayKey()] ?? 0 }
    var weekTotal: Int { lastDays(7).map(\.1).reduce(0, +) }
    var allTotal: Int { daily.values.reduce(0, +) }
    func lastDays(_ n: Int) -> [(Date, Int)] {
        (0..<n).reversed().map { i in
            let dt = Calendar.current.date(byAdding: .day, value: -i, to: Date())!
            return (dt, daily[Self.dayKey(dt)] ?? 0)
        }
    }
}
