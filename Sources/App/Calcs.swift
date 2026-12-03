import SwiftUI

// MARK: - اجزای مشترک

/// ورودیِ عددی با جداکنندهٔ هزارگان و ارقامِ فارسی.
struct NumField: View {
    let title: String
    @Binding var value: Double
    var unit = ""
    var decimals = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Fa.font(13, bold: true)).foregroundColor(Theme.muted)
            HStack {
                TextField("۰", text: $text)
                    .keyboardType(decimals ? .decimalPad : .numberPad)
                    .font(Fa.font(20, bold: true)).foregroundColor(Theme.text)
                    .focused($focused)
                    .onChange(of: text) { t in
                        let v = Fa.parse(t.replacingOccurrences(of: "٬", with: "").replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "٫", with: ".")) ?? 0
                        if v != value { value = v }
                        if !decimals {
                            let f = Fa.num(v)
                            if v > 0, f != t { text = f }
                        }
                    }
                if !unit.isEmpty { Text(unit).font(Fa.font(13)).foregroundColor(Theme.muted) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? Theme.primary : Theme.stroke, lineWidth: focused ? 1.5 : 0.8))
        }
        .onAppear { if value > 0 { text = decimals ? Fa.num(value, digits: 2) : Fa.num(value) } }
    }
}

struct Row: View {
    let title: String
    let value: String
    var big = false
    var color: Color = Theme.text
    var body: some View {
        HStack {
            Text(title).font(Fa.font(big ? 15 : 13.5, bold: big)).foregroundColor(big ? Theme.text : Theme.muted)
            Spacer()
            Text(value).font(Fa.font(big ? 20 : 15, bold: true)).foregroundColor(color).multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

struct ResultCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 10) { content }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.surface2))
    }
}

func toman(_ v: Double) -> String { Fa.num(v.rounded()) + " تومان" }

// MARK: - قسطِ وام
struct LoanView: View {
    @AppStorage("loan.p") private var p: Double = 100_000_000
    @AppStorage("loan.r") private var r: Double = 23
    @AppStorage("loan.n") private var n: Double = 36
    @State private var showTable = false

    private var monthly: Double {
        let i = r / 1200
        guard n > 0 else { return 0 }
        if i == 0 { return p / n }
        let f = pow(1 + i, n)
        return p * i * f / (f - 1)
    }
    var body: some View {
        VStack(spacing: 12) {
            NumField(title: "مبلغِ وام", value: $p, unit: "تومان")
            HStack(spacing: 10) {
                NumField(title: "سودِ سالانه", value: $r, unit: "درصد", decimals: true)
                NumField(title: "تعدادِ اقساط", value: $n, unit: "ماه")
            }
            ResultCard {
                Row(title: "قسطِ ماهانه", value: toman(monthly), big: true, color: Theme.primary)
                Divider()
                Row(title: "کلِ بازپرداخت", value: toman(monthly * n))
                Row(title: "مجموعِ سود", value: toman(max(0, monthly * n - p)))
                Row(title: "نسبتِ سود به اصل", value: Fa.num(p > 0 ? max(0, monthly * n - p) / p * 100 : 0, digits: 1) + "٪")
            }
            Button { showTable.toggle() } label: {
                Label(showTable ? "بستنِ جدولِ اقساط" : "جدولِ اقساط", systemImage: "tablecells").font(Fa.font(14, bold: true))
            }
            if showTable { schedule }
            Text("محاسبه به روشِ اقساطِ مساوی (روشِ رایجِ بانک‌ها). کارمزد و بیمه را در نظر نمی‌گیرد.")
                .font(Fa.font(11.5)).foregroundColor(Theme.muted)
        }
    }
    private var schedule: some View {
        let i = r / 1200
        var bal = p
        var rows: [(Int, Double, Double, Double)] = []
        for k in 1...max(1, min(Int(n), 360)) {
            let interest = bal * i
            let principal = monthly - interest
            bal = max(0, bal - principal)
            rows.append((k, principal, interest, bal))
        }
        return VStack(spacing: 6) {
            HStack { Text("قسط"); Spacer(); Text("اصل"); Spacer(); Text("سود"); Spacer(); Text("مانده") }
                .font(Fa.font(12, bold: true)).foregroundColor(Theme.muted)
            ForEach(rows, id: \.0) { row in
                HStack {
                    Text(Fa.num(row.0)).frame(width: 34, alignment: .leading)
                    Spacer(); Text(Fa.num((row.1 / 1000).rounded()) + "k")
                    Spacer(); Text(Fa.num((row.2 / 1000).rounded()) + "k")
                    Spacer(); Text(Fa.num((row.3 / 1000).rounded()) + "k")
                }.font(Fa.font(12.5))
            }
            Text("ارقام به هزار تومان (k)").font(Fa.font(11)).foregroundColor(Theme.muted)
        }.card(12)
    }
}

// MARK: - سودِ سپرده
struct DepositView: View {
    @AppStorage("dep.a") private var a: Double = 500_000_000
    @AppStorage("dep.r") private var r: Double = 23
    @AppStorage("dep.m") private var m: Double = 12
    @State private var compound = false
    var body: some View {
        let simple = a * r / 100 / 12
        let comp = a * (pow(1 + r / 1200, m) - 1)
        VStack(spacing: 12) {
            NumField(title: "مبلغِ سپرده", value: $a, unit: "تومان")
            HStack(spacing: 10) {
                NumField(title: "سودِ سالانه", value: $r, unit: "درصد", decimals: true)
                NumField(title: "مدت", value: $m, unit: "ماه")
            }
            Picker("", selection: $compound) { Text("سودِ ماهانه (برداشت)").tag(false); Text("مرکب (سود روی سود)").tag(true) }.pickerStyle(.segmented)
            ResultCard {
                if compound {
                    Row(title: "سودِ کلِ دوره", value: toman(comp), big: true, color: Theme.primary)
                    Divider()
                    Row(title: "موجودی در پایانِ دوره", value: toman(a + comp))
                } else {
                    Row(title: "سودِ هر ماه", value: toman(simple), big: true, color: Theme.primary)
                    Divider()
                    Row(title: "سودِ کلِ دوره", value: toman(simple * m))
                    Row(title: "سودِ روزانه", value: toman(a * r / 100 / 365))
                }
            }
        }
    }
}

// MARK: - درصد و تخفیف
struct PercentView: View {
    @State private var price: Double = 1_250_000
    @State private var off: Double = 15
    @State private var x: Double = 80
    @State private var y: Double = 120
    var body: some View {
        VStack(spacing: 14) {
            Text("تخفیف").font(Fa.font(15, bold: true)).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                NumField(title: "قیمت", value: $price, unit: "تومان")
                NumField(title: "تخفیف", value: $off, unit: "٪", decimals: true).frame(width: 120)
            }
            ResultCard {
                Row(title: "قیمت بعد از تخفیف", value: toman(price * (1 - off / 100)), big: true, color: Theme.primary)
                Row(title: "مبلغِ تخفیف", value: toman(price * off / 100))
            }
            Text("دو عدد").font(Fa.font(15, bold: true)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            HStack(spacing: 10) {
                NumField(title: "عددِ اول (قبل)", value: $x, decimals: true)
                NumField(title: "عددِ دوم (بعد)", value: $y, decimals: true)
            }
            ResultCard {
                Row(title: "درصدِ تغییر", value: (y >= x ? "+" : "−") + Fa.num(x != 0 ? abs((y - x) / x * 100) : 0, digits: 1) + "٪", big: true,
                    color: y >= x ? Color(hex: 0x10B981) : Theme.danger)
                Row(title: "عددِ اول چند درصدِ دومی است", value: Fa.num(y != 0 ? x / y * 100 : 0, digits: 1) + "٪")
                Row(title: Fa.num(x, digits: 1) + " درصدِ " + Fa.num(y, digits: 1), value: Fa.num(x * y / 100, digits: 2))
            }
        }
    }
}

// MARK: - ارزشِ افزوده
struct VatView: View {
    @State private var amount: Double = 2_000_000
    @AppStorage("vat.rate") private var rate: Double = 10
    @State private var includes = false
    var body: some View {
        let base = includes ? amount / (1 + rate / 100) : amount
        VStack(spacing: 12) {
            NumField(title: "مبلغ", value: $amount, unit: "تومان")
            NumField(title: "نرخِ مالیات بر ارزشِ افزوده", value: $rate, unit: "٪", decimals: true)
            Picker("", selection: $includes) { Text("مبلغ بدونِ مالیات است").tag(false); Text("مالیات داخلِ مبلغ است").tag(true) }.pickerStyle(.segmented)
            ResultCard {
                Row(title: "مبلغِ بدونِ مالیات", value: toman(base))
                Row(title: "مالیات", value: toman(base * rate / 100))
                Divider()
                Row(title: "جمع با مالیات", value: toman(base * (1 + rate / 100)), big: true, color: Theme.primary)
            }
            Text("نرخ را می‌توانی عوض کنی؛ حساب‌یار آخرین نرخی را که وارد کرده‌ای نگه می‌دارد.").font(Fa.font(11.5)).foregroundColor(Theme.muted)
        }
    }
}

// MARK: - طلا، سکه و مهریه
struct GoldView: View {
    @StateObject private var rates = Rates.shared
    @AppStorage("gold.coins") private var coins: Double = 114
    @AppStorage("gold.grams") private var grams: Double = 10
    @AppStorage("gold.kind") private var kind = "sekee"
    var body: some View {
        VStack(spacing: 12) {
            RatesStatus()
            Text("مهریه یا داراییِ سکه").font(Fa.font(15, bold: true)).frame(maxWidth: .infinity, alignment: .leading)
            Picker("", selection: $kind) { Text("امامی").tag("sekee"); Text("بهار آزادی").tag("sekeb"); Text("نیم").tag("nim"); Text("ربع").tag("rob"); Text("گرمی").tag("gerami") }
                .pickerStyle(.segmented)
            NumField(title: "تعدادِ سکه", value: $coins, unit: "عدد")
            ResultCard {
                Row(title: "ارزشِ روز", value: rates.toman(kind).map { toman($0 * coins) } ?? "—", big: true, color: Theme.primary)
                Row(title: "قیمتِ هر سکه", value: rates.toman(kind).map { toman($0) } ?? "—")
            }
            Text("طلای آب‌شده و زیورآلات").font(Fa.font(15, bold: true)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            NumField(title: "وزن", value: $grams, unit: "گرم", decimals: true)
            ResultCard {
                Row(title: "طلای ۱۸ عیار", value: rates.toman("geram18").map { toman($0 * grams) } ?? "—", big: true, color: Theme.primary)
                Row(title: "طلای ۲۴ عیار", value: rates.toman("geram24").map { toman($0 * grams) } ?? "—")
                Row(title: "نقره", value: rates.toman("silver_999").map { toman($0 * grams) } ?? "—")
            }
            Text("ارزشِ بدونِ اجرت و مالیات. مهریه بر اساسِ شاخصِ تورم (وجهِ رایج) را بانکِ مرکزی اعلام می‌کند و در این‌جا حساب نمی‌شود.")
                .font(Fa.font(11.5)).foregroundColor(Theme.muted)
        }
        .task { await rates.load() }
    }
}

// MARK: - تبدیلِ ارز
struct CurrencyView: View {
    @StateObject private var rates = Rates.shared
    @AppStorage("cur.key") private var key = "price_dollar_rl"
    @AppStorage("cur.amount") private var amount: Double = 100
    @State private var toRial = true
    var body: some View {
        VStack(spacing: 12) {
            RatesStatus()
            Picker("ارز", selection: $key) {
                ForEach(rates.currencies, id: \.key) { c in Text(c.title).tag(c.key) }
            }.pickerStyle(.menu).font(Fa.font(15))
                .frame(maxWidth: .infinity, alignment: .leading).card(10)
            Picker("", selection: $toRial) { Text("ارز ← تومان").tag(true); Text("تومان ← ارز").tag(false) }.pickerStyle(.segmented)
            NumField(title: toRial ? "مقدارِ ارز" : "مبلغ به تومان", value: $amount, decimals: toRial)
            ResultCard {
                if let r = rates.toman(key) {
                    Row(title: "نتیجه", value: toRial ? toman(amount * r) : Fa.num(amount / r, digits: 2) + " " + (rates.title(key) ?? ""), big: true, color: Theme.primary)
                    Row(title: "نرخِ هر واحد", value: toman(r))
                } else { Row(title: "نتیجه", value: "—") }
            }
            Text("نرخِ بازارِ آزاد، چند دقیقه‌ای یک‌بار به‌روز می‌شود.").font(Fa.font(11.5)).foregroundColor(Theme.muted)
        }
        .task { await rates.load() }
    }
}

// MARK: - سن و فاصلهٔ دو تاریخ
struct DatesView: View {
    @State private var birth = Calendar.current.date(byAdding: .year, value: -28, to: Date())!
    @State private var a = Date()
    @State private var b = Calendar.current.date(byAdding: .day, value: 100, to: Date())!
    var body: some View {
        let cal = Fa.persianCal
        let age = cal.dateComponents([.year, .month, .day], from: birth, to: Date())
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b)).day ?? 0
        let next = nextBirthday(cal)
        VStack(spacing: 12) {
            Text("سن").font(Fa.font(15, bold: true)).frame(maxWidth: .infinity, alignment: .leading)
            DatePicker("تاریخِ تولد", selection: $birth, in: ...Date(), displayedComponents: .date)
                .environment(\.calendar, cal).environment(\.locale, Fa.locale).font(Fa.font(14)).card(12)
            ResultCard {
                Row(title: "سنِ دقیق", value: "\(Fa.num(age.year ?? 0)) سال، \(Fa.num(age.month ?? 0)) ماه و \(Fa.num(age.day ?? 0)) روز", big: true, color: Theme.primary)
                Row(title: "روزهای زندگی", value: Fa.num(cal.dateComponents([.day], from: birth, to: Date()).day ?? 0) + " روز")
                Row(title: "تا تولدِ بعدی", value: Fa.num(next) + " روز")
            }
            Text("فاصلهٔ دو تاریخ").font(Fa.font(15, bold: true)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            VStack {
                DatePicker("از", selection: $a, displayedComponents: .date)
                DatePicker("تا", selection: $b, displayedComponents: .date)
            }.environment(\.calendar, cal).environment(\.locale, Fa.locale).font(Fa.font(14)).card(12)
            ResultCard {
                Row(title: "فاصله", value: Fa.num(abs(days)) + " روز", big: true, color: Theme.primary)
                Row(title: "به هفته", value: Fa.num(Double(abs(days)) / 7, digits: 1) + " هفته")
                Row(title: "تاریخِ دوم", value: Fa.date(b))
            }
        }
    }
    private func nextBirthday(_ cal: Calendar) -> Int {
        let now = cal.startOfDay(for: Date())
        var c = cal.dateComponents([.month, .day], from: birth)
        c.year = cal.component(.year, from: now)
        guard var d = cal.date(from: c) else { return 0 }
        if d < now { c.year! += 1; d = cal.date(from: c) ?? d }
        return cal.dateComponents([.day], from: now, to: d).day ?? 0
    }
}

// MARK: - دنگ
struct SplitView: View {
    @State private var total: Double = 1_840_000
    @State private var people: Double = 4
    @State private var tip: Double = 0
    var body: some View {
        let sum = total * (1 + tip / 100)
        VStack(spacing: 12) {
            NumField(title: "جمعِ صورتحساب", value: $total, unit: "تومان")
            HStack(spacing: 10) {
                NumField(title: "تعدادِ نفرات", value: $people, unit: "نفر")
                NumField(title: "انعام / سرویس", value: $tip, unit: "٪", decimals: true)
            }
            ResultCard {
                Row(title: "سهمِ هر نفر", value: toman(people > 0 ? sum / people : 0), big: true, color: Theme.primary)
                Row(title: "جمع با انعام", value: toman(sum))
                Row(title: "سهمِ گردشده (به هزار تومان)", value: toman(people > 0 ? (sum / people / 1000).rounded(.up) * 1000 : 0))
            }
            ShareLink(item: "سهمِ هر نفر از \(toman(sum)): \(toman(people > 0 ? sum / people : 0)) — حساب‌شده با حساب‌یار") {
                Label("فرستادن برای دوستان", systemImage: "square.and.arrow.up").font(Fa.font(14, bold: true))
            }
        }
    }
}
