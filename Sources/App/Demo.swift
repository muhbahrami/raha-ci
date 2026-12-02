import SwiftUI

/// حالتِ نمایشی برای اسکرین‌شات‌ها: `-shot <mode>` و `-dark` (بدونِ شبکه).
enum Demo {
    static let mode: String? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-shot"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()
    static var on: Bool { mode != nil }
    static let dark: Bool = ProcessInfo.processInfo.arguments.contains("-dark")

    static var startTab: MainTab {
        switch mode {
        case "history": return .history
        case "ask": return .ask
        default: return .translate
        }
    }

    static let sampleText = "It's raining cats and dogs, so let's grab a bite nearby and call it a day."
    static var sampleResult: Item? {
        guard mode == "home" || mode == "text" else { return nil }
        return Item(kind: .text, src: "en", dst: "fa", source: sampleText,
                    text: "بارانِ شدیدی می‌بارد، پس بیا همین نزدیکی یک چیزی بخوریم و کار را برای امروز تمام کنیم.",
                    alts: ["هوا حسابی بارانی است؛ بیا یک لقمه همین دور و بر بخوریم و دیگر بساط را جمع کنیم."],
                    notes: "«raining cats and dogs» یعنی بارانِ خیلی شدید و «call it a day» یعنی کار را برای امروز تمام کردن.")
    }
    static let menu = Item(kind: .photo, src: "fr", dst: "fa", source: "MENU — Café Lumière",
                           text: "منو — کافه لومیر",
                           lines: [MenuLine(src: "Croque Monsieur — 12 €", dst: "کروک مسیو — ۱۲ یورو", note: "ساندویچ گرمِ فرانسوی با ژامبون و پنیرِ ذوب‌شده"),
                                   MenuLine(src: "Soupe à l'oignon — 9 €", dst: "سوپِ پیاز — ۹ یورو", note: "سوپِ سنتیِ فرانسوی با پیازِ کاراملی، نانِ برشته و پنیر"),
                                   MenuLine(src: "Tarte Tatin — 7 €", dst: "تارت تاتن — ۷ یورو", note: "دسرِ سیبِ کاراملی که وارونه پخته می‌شود")])

    @MainActor static var singleScreen: AnyView? {
        switch mode {
        case "photo": return AnyView(NavigationStack { ScrollView { ResultCard(item: menu).padding(16) }.background(Backdrop()).navigationTitle("ترجمهٔ عکس") })
        case "voice": return AnyView(RecorderSheet(dst: "en") { _ in })
        case "doc": return AnyView(NavigationStack { DocTranslateView() })
        case "wallet": return AnyView(NavigationStack { WalletView() })
        default: return nil
        }
    }

    @MainActor static func fillWallet(_ app: AppModel) {
        app.wallet = WalletInfo(balance: 486_000, freeAvailable: false,
                                estimates: ["text": 14_000, "photo": 62_000, "voice": 14_000, "doc": 69_000, "ask": 28_000],
                                packages: [("w_50k", "شارژ ۵۰٬۰۰۰ تومان", 500_000), ("w_100k", "شارژ ۱۰۰٬۰۰۰ تومان", 1_000_000),
                                           ("w_250k", "شارژ ۲۵۰٬۰۰۰ تومان", 2_500_000)])
        app.walletLoaded = true
    }

    static var walletLines: [WalletLine] {
        [WalletLine(rial: 1_000_000, note: "شارژِ کیف‌پول", kind: "topup", at: Date().addingTimeInterval(-86400 * 2)),
         WalletLine(rial: -9_000, note: "ترجمهٔ متن", kind: "debit", at: Date().addingTimeInterval(-7200)),
         WalletLine(rial: -41_000, note: "ترجمهٔ عکس", kind: "debit", at: Date().addingTimeInterval(-3600))]
    }

    static let chat: [ChatMsg] = mode == "ask" ? [
        ChatMsg(user: true, text: "«Break a leg» یعنی چه؟"),
        ChatMsg(user: false, text: "یعنی «موفق باشی!» 🎭\nاین اصطلاح را بیشتر پیش از اجرا یا امتحان به کسی می‌گویند. ریشه‌اش خرافه‌ای در تئاتر است: آرزوی موفقیتِ مستقیم را بدشگون می‌دانستند.\n\nمثال: «Big interview today? Break a leg!» — «امروز مصاحبهٔ مهم داری؟ موفق باشی!»"),
    ] : []

    @MainActor static func fillStore(_ s: Store) {
        s.src = "auto"; s.dst = "fa"
        var a = Item(kind: .text, src: "en", dst: "fa", source: sampleText, text: "بارانِ شدیدی می‌بارد، پس بیا همین نزدیکی یک چیزی بخوریم و کار را برای امروز تمام کنیم.")
        a.starred = true
        let b = Item(kind: .voice, src: "fa", dst: "tr", source: "ببخشید، ایستگاهِ مترو کجاست؟", text: "Affedersiniz, metro istasyonu nerede?",
                     created: Date().addingTimeInterval(-5400))
        var c = menu; c.created = Date().addingTimeInterval(-86400)
        var d = Item(kind: .doc, src: "en", dst: "fa", source: "Terms of Service…", text: "شرایطِ استفاده از خدمات…", created: Date().addingTimeInterval(-86400 * 3))
        d.title = "Terms of Service"
        let e = Item(kind: .text, src: "fa", dst: "de", source: "یک وقتِ ملاقات برای هفتهٔ آینده می‌خواهم.", text: "Ich hätte gern einen Termin für nächste Woche.",
                     created: Date().addingTimeInterval(-86400 * 4))
        s.items = [a, b, c, d, e]
    }
}
