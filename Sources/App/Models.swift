import Foundation
import SwiftUI

struct Lang: Identifiable, Hashable {
    let id: String          // کدِ زبان
    let name: String
    let flag: String
    var rtl: Bool { ["fa", "ar", "ur"].contains(id) }
}

enum Langs {
    static let all: [Lang] = [
        Lang(id: "fa", name: "فارسی", flag: "🇮🇷"), Lang(id: "en", name: "انگلیسی", flag: "🇬🇧"),
        Lang(id: "ar", name: "عربی", flag: "🇸🇦"), Lang(id: "tr", name: "ترکی استانبولی", flag: "🇹🇷"),
        Lang(id: "de", name: "آلمانی", flag: "🇩🇪"), Lang(id: "fr", name: "فرانسوی", flag: "🇫🇷"),
        Lang(id: "es", name: "اسپانیایی", flag: "🇪🇸"), Lang(id: "it", name: "ایتالیایی", flag: "🇮🇹"),
        Lang(id: "ru", name: "روسی", flag: "🇷🇺"), Lang(id: "zh", name: "چینی", flag: "🇨🇳"),
        Lang(id: "ja", name: "ژاپنی", flag: "🇯🇵"), Lang(id: "ko", name: "کره‌ای", flag: "🇰🇷"),
        Lang(id: "hy", name: "ارمنی", flag: "🇦🇲"), Lang(id: "az", name: "ترکی آذربایجانی", flag: "🇦🇿"),
        Lang(id: "ur", name: "اردو", flag: "🇵🇰"), Lang(id: "hi", name: "هندی", flag: "🇮🇳"),
        Lang(id: "pt", name: "پرتغالی", flag: "🇵🇹"), Lang(id: "nl", name: "هلندی", flag: "🇳🇱"),
    ]
    static func by(_ code: String) -> Lang? { all.first { $0.id == code } }
    static func name(_ code: String) -> String { code == "auto" ? "تشخیصِ خودکار" : (by(code)?.name ?? code) }
}

struct Style: Identifiable, Hashable { let id: String; let title: String }
let styles: [Style] = [Style(id: "natural", title: "روان"), Style(id: "formal", title: "رسمی"), Style(id: "casual", title: "خودمانی"),
                       Style(id: "literal", title: "دقیق و وفادار"), Style(id: "simple", title: "ساده")]

enum Kind: String, Codable { case text, photo, voice, doc
    var icon: String {
        switch self { case .text: return "character.bubble.fill"; case .photo: return "camera.fill"
        case .voice: return "mic.fill"; case .doc: return "doc.richtext.fill" }
    }
    var title: String {
        switch self { case .text: return "متن"; case .photo: return "عکس"; case .voice: return "صدا"; case .doc: return "سند" }
    }
}

struct MenuLine: Codable, Hashable { var src: String; var dst: String; var note: String }

/// یک ترجمه در تاریخچه (فقط روی همین گوشی).
struct Item: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: Kind
    var src: String            // کدِ زبانِ مبدأ (تشخیص‌داده‌شده)
    var dst: String
    var source: String
    var text: String
    var alts: [String] = []
    var notes: String = ""
    var lines: [MenuLine] = []
    var title: String = ""
    var created = Date()
    var starred = false
    var cost = 0

    var heading: String {
        if !title.isEmpty { return title }
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        return s.isEmpty ? kind.title : String(s.prefix(60))
    }
}

enum Parse {
    static func item(_ r: [String: Any], kind: Kind, dst: String, source: String = "") -> Item {
        let lines = (r["items"] as? [[String: Any]] ?? []).map {
            MenuLine(src: $0["src"] as? String ?? "", dst: $0["dst"] as? String ?? "", note: $0["note"] as? String ?? "")
        }
        return Item(kind: kind, src: r["detected"] as? String ?? "", dst: dst,
                    source: (r["source"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? source,
                    text: r["text"] as? String ?? "", alts: (r["alts"] as? [String] ?? []).filter { !$0.isEmpty },
                    notes: r["notes"] as? String ?? "", lines: lines, cost: (r["cost_rial"] as? NSNumber)?.intValue ?? 0)
    }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    private let d = UserDefaults.standard

    @Published var items: [Item] = [] { didSet { save() } }
    @Published var src: String = UserDefaults.standard.string(forKey: "src") ?? "auto" { didSet { d.set(src, forKey: "src") } }
    @Published var dst: String = UserDefaults.standard.string(forKey: "dst") ?? "en" { didSet { d.set(dst, forKey: "dst") } }
    @Published var style: String = UserDefaults.standard.string(forKey: "style") ?? "natural" { didSet { d.set(style, forKey: "style") } }
    @Published var recent: [String] = (UserDefaults.standard.array(forKey: "recent") as? [String]) ?? ["en", "fa", "tr", "ar"] {
        didSet { d.set(recent, forKey: "recent") }
    }

    private init() {
        if Demo.on { Demo.fillStore(self); return }
        if let data = d.data(forKey: "items"), let v = try? JSONDecoder().decode([Item].self, from: data) { items = v }
    }

    private func save() {
        guard !Demo.on else { return }
        if let data = try? JSONEncoder().encode(items) { d.set(data, forKey: "items") }
    }

    func use(_ code: String) {
        guard code != "auto" else { return }
        recent.removeAll { $0 == code }
        recent.insert(code, at: 0)
        if recent.count > 6 { recent = Array(recent.prefix(6)) }
    }

    @discardableResult
    func add(_ it: Item) -> Item {
        items.insert(it, at: 0)
        if items.count > 500 { items = Array(items.prefix(500)) }
        return it
    }
    func remove(_ it: Item) { items.removeAll { $0.id == it.id } }
    func toggleStar(_ it: Item) { if let i = items.firstIndex(where: { $0.id == it.id }) { items[i].starred.toggle() } }
}

enum Fmt {
    private static let digits: [Character] = ["۰", "۱", "۲", "۳", "۴", "۵", "۶", "۷", "۸", "۹"]

    static func fa(_ s: String) -> String {
        String(s.map { c in
            if let v = c.wholeNumberValue, c.isASCII { return digits[v] }
            return c
        })
    }

    static func num(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        f.usesGroupingSeparator = true
        f.groupingSize = 3
        f.groupingSeparator = "٬"
        return fa(f.string(from: NSNumber(value: n)) ?? "\(n)")
    }

    static func toman(rial: Int) -> String { num(rial / 10) + " تومان" }

    static func jalali(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .persian)
        f.locale = Locale(identifier: "fa_IR")
        f.dateFormat = "d MMMM، HH:mm"
        return f.string(from: date)
    }

    static func count(_ s: String) -> String { num(s.count) + " نویسه" }
}

/// متن در جهتِ زبانِ خودش (فارسی راست‌به‌چپ، انگلیسی چپ‌به‌راست)، قابلِ انتخاب.
struct LangText: View {
    let text: String
    let lang: String
    var size: CGFloat = 16
    var color: Color = Theme.text
    var bold = false
    private var rtl: Bool { Langs.by(lang)?.rtl ?? Self.looksRTL(text) }
    var body: some View {
        Text(text)
            .font(rtl ? Theme.font(size, bold: bold) : .system(size: size, weight: bold ? .semibold : .regular))
            .foregroundColor(color)
            .lineSpacing(rtl ? 4 : 2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
    static func looksRTL(_ s: String) -> Bool {
        let letters = s.unicodeScalars.filter { CharacterSet.letters.contains($0) }.prefix(80)
        guard !letters.isEmpty else { return true }
        let r = letters.filter { (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFEFF).contains($0.value) }.count
        return r * 2 >= letters.count
    }
}
