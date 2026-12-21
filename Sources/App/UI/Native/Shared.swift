import SwiftUI
import AudioToolbox
import UIKit

/// رنگ‌ها و اجزای مشترکِ ظاهرِ «بومیِ آیفون»
extension Color {
    static let iosGreen = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
    static let iosRed = Color(red: 1, green: 59 / 255, blue: 48 / 255)
    static let iosKey = Color(red: 0.898, green: 0.898, blue: 0.918)
    static let iosBubbleGray = Color(red: 233 / 255, green: 233 / 255, blue: 235 / 255)
    static let iosSecondary = Color(red: 0.557, green: 0.557, blue: 0.576)
}

enum Fmt {
    /// زمانِ کوتاه مثلِ Recents/Messages: امروز → 10:42، دیروز → Yesterday، این هفته → Monday، بقیه → 12/14/26
    static func short(_ d: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US")
        if cal.isDateInToday(d) { f.dateFormat = "h:mm a"; return f.string(from: d) }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: d, to: Date()).day, days < 7 { f.dateFormat = "EEEE"; return f.string(from: d) }
        f.dateFormat = "M/d/yy"; return f.string(from: d)
    }
    /// جداکنندهٔ زمان در گفت‌وگو: «Today 10:42 AM»
    static func threadHeader(_ d: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm a"
        if cal.isDateInToday(d) { return "Today " + f.string(from: d) }
        if cal.isDateInYesterday(d) { return "Yesterday " + f.string(from: d) }
        f.dateFormat = "EEE, MMM d 'at' h:mm a"; return f.string(from: d)
    }
    /// نمایشِ شماره: 0912 345 6789 / +98 912 345 6789
    static func number(_ raw: String) -> String {
        let s = latin(raw)
        let d = s.filter { $0.isNumber }
        if s.hasPrefix("+98") && d.count == 12 {
            let a = Array(d); return "+98 \(String(a[2..<5])) \(String(a[5..<8])) \(String(a[8...]))"
        }
        if d.count == 11 && d.hasPrefix("09") {
            let a = Array(d); return "\(String(a[0..<4])) \(String(a[4..<7])) \(String(a[7...]))"
        }
        return s
    }
    static func latin(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if (0x6F0...0x6F9).contains(u.value), let c = Unicode.Scalar(u.value - 0x6F0 + 48) { out.append(c) }
            else if (0x660...0x669).contains(u.value), let c = Unicode.Scalar(u.value - 0x660 + 48) { out.append(c) }
            else { out.append(u) }
        }
        return String(out)
    }
}

/// آواتارِ خاکستریِ گرد با حروفِ اول (مثلِ Contacts/Messages)
struct Avatar: View {
    let name: String?
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.66), Color(white: 0.53)], startPoint: .top, endPoint: .bottom))
            if let i = initials {
                Text(i).font(.system(size: size * 0.42, weight: .medium)).foregroundColor(.white)
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.5)).foregroundColor(.white).offset(y: size * 0.06)
            }
        }.frame(width: size, height: size)
    }
    private var initials: String? {
        guard let n = name?.trimmingCharacters(in: .whitespaces), !n.isEmpty, !(n.first?.isNumber ?? true), n.first != "+" else { return nil }
        let parts = n.split(separator: " ").prefix(2).compactMap { $0.first }
        return parts.isEmpty ? nil : String(parts).uppercased()
    }
}

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    /// صدای DTMF ِ صفحه‌کلیدِ خودِ آیفون (شناسه‌های سیستمیِ ۱۲۰۰ تا ۱۲۱۱)
    static func dtmf(_ k: String) {
        let map: [String: SystemSoundID] = ["0": 1200, "1": 1201, "2": 1202, "3": 1203, "4": 1204, "5": 1205,
                                            "6": 1206, "7": 1207, "8": 1208, "9": 1209, "*": 1210, "#": 1211]
        if let id = map[k] { AudioServicesPlaySystemSound(id) }
    }
}

/// برچسبِ نوعِ شماره (مثلِ «mobile»)
func numberLabel(_ n: String) -> String {
    let d = Fmt.latin(n).filter { $0.isNumber }
    if d.hasPrefix("09") || d.hasPrefix("989") { return "mobile" }
    return "phone"
}


/// جهتِ متن از اولین حرفِ قوی (مثلِ Messages: پیامِ فارسی راست‌چین، انگلیسی چپ‌چین)
extension String {
    var isRTLText: Bool {
        for u in unicodeScalars {
            switch u.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x024F: return false
            default: continue
            }
        }
        return false
    }
}

extension View {
    /// متنِ چندخطی با جهتِ خودش؛ چیدمانِ بیرونی دست نمی‌خورد
    func textDirection(of text: String) -> some View {
        let rtl = text.isRTLText
        return self.environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
            .multilineTextAlignment(.leading)
    }
}

extension String {
    /// نمایشِ تمیزِ پیامک: ی/ک ِ عربی → فارسی، فاصله‌های پشتِ‌هم یکی، فاصلهٔ قبل از دونقطه/ویرگول حذف
    var displayText: String {
        var t = self.replacingOccurrences(of: "ي", with: "ی").replacingOccurrences(of: "ك", with: "ک")
            .replacingOccurrences(of: "\r\n", with: "\n")
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        for p in [" :", " ،", " ,", " ."] { t = t.replacingOccurrences(of: p, with: String(p.dropFirst())) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
