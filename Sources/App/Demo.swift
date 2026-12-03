import Foundation

enum Demo {
    static var mode: String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-shot"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    static var on: Bool { mode != nil }
    static var tab: Int {
        switch mode {
        case "khatm": return 1
        case "stats": return 2
        default: return 0
        }
    }
    static let khatms: [Khatm] = [
        Khatm(code: "K7Q2XA", title: "۱۴ هزار صلوات برای شفای مادر", target: 14000, count: 9_412, members: 23, mine: true),
        Khatm(code: "M4R8PZ", title: "ختمِ استغفارِ خانوادگی", target: 5000, count: 1_870, members: 7, mine: false),
    ]
    @MainActor static func fill(_ s: Tasbih) {
        s.current = Dhikr.builtin[0]; s.count = 67; s.rounds = 2
        var d: [String: Int] = [:]
        for (i, n) in [180, 340, 120, 510, 260, 410, 233].enumerated() {
            d[Tasbih.dayKey(Calendar.current.date(byAdding: .day, value: -i, to: Date())!)] = n
        }
        s.daily = d
        s.perDhikr = ["salavat": 1240, "subhan": 330, "hamd": 330, "akbar": 340, "istighfar": 210]
    }
}
