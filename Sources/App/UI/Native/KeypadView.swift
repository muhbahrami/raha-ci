import SwiftUI
import UIKit

/// صفحه‌کلیدِ «Phone»ِ آیفون: شمارهٔ بزرگ، مخاطبِ هم‌خوان زیرِ شماره، حروف زیرِ ارقام، صدای DTMF، نگه‌داشتنِ ۰ = «+»،
/// نگه‌داشتنِ پاک‌کن = پاک‌کردنِ همه، لمسِ طولانیِ شماره = Paste. کدِ * یا # = USSD روی سیم‌کارتِ میزبان.
struct KeypadView: View {
    @EnvironmentObject var calls: CallManager
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var contacts: ContactsStore
    @State private var number = ""
    @State private var lineSel: Int? = nil
    private let keys: [(String, String)] = [("1", ""), ("2", "A B C"), ("3", "D E F"), ("4", "G H I"), ("5", "J K L"), ("6", "M N O"),
                                            ("7", "P Q R S"), ("8", "T U V"), ("9", "W X Y Z"), ("*", ""), ("0", "+"), ("#", "")]

    var body: some View {
        GeometryReader { g in
            screen(k: min(80, (g.size.width - 144) / 3))
        }
        .background(Color.white)
    }

    private func screen(k: CGFloat) -> some View {
        VStack(spacing: 0) {
            ConnectionPill()
            LinePicker(selection: $lineSel, fallback: model.voiceSlot).padding(.top, 6)
            Spacer(minLength: 8)
            display
            Spacer(minLength: 8)
            pad(k)
            Spacer(minLength: 24)
        }
        .frame(maxWidth: .infinity)
    }

    private var display: some View {
        VStack(spacing: 6) {
            Text(Fmt.number(number))
                .font(.system(size: number.count > 13 ? 30 : 38, weight: .regular))
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(height: 46)
                .padding(.horizontal, 24)
                .contextMenu {
                    Button { if let s = UIPasteboard.general.string { number = sanitize(s) } } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                    if !number.isEmpty { Button { UIPasteboard.general.string = number } label: { Label("Copy", systemImage: "doc.on.doc") } }
                }
            matchLine.font(.system(size: 17)).frame(height: 22)
        }
    }

    @ViewBuilder private var matchLine: some View {
        if let m = match {
            Button { number = sanitize(m.number) } label: {
                Text(m.name).foregroundColor(.primary) + Text("  " + numberLabel(m.number)).foregroundColor(.iosSecondary)
            }
        } else if number.count >= 3, !isUssd {
            Text("Add Number").foregroundColor(.accentColor)
        } else {
            Text(" ")
        }
    }

    private func pad(_ k: CGFloat) -> some View {
        VStack(spacing: 15) {
            ForEach(0..<4, id: \.self) { r in
                HStack(spacing: 28) {
                    ForEach(0..<3, id: \.self) { c in key(keys[r * 3 + c], k) }
                }
            }
            HStack(spacing: 28) {
                Color.clear.frame(width: k, height: k)
                callButton(k)
                deleteButton(k)
            }
        }
    }

    private func key(_ key: (String, String), _ k: CGFloat) -> some View {
        KeyButton(digit: key.0, letters: key.1, size: k) {
            Haptic.tap(); Haptic.dtmf(key.0); number += key.0
        } onLong: {
            if key.0 == "0" { Haptic.tap(); number += "+" }
        }
    }

    private func callButton(_ k: CGFloat) -> some View {
        Button(action: dial) {
            Image(systemName: "phone.fill").font(.system(size: k * 0.4)).foregroundColor(.white)
                .frame(width: k, height: k).background(Circle().fill(Color.iosGreen))
        }
    }

    private func deleteButton(_ k: CGFloat) -> some View {
        Button { if !number.isEmpty { Haptic.tap(); number.removeLast() } } label: {
            Image(systemName: "delete.left.fill").font(.system(size: k * 0.32)).foregroundColor(Color(white: 0.75))
                .frame(width: k, height: k)
        }
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in number = "" })
        .opacity(number.isEmpty ? 0 : 1).disabled(number.isEmpty)
    }

    private var isUssd: Bool { number.hasPrefix("*") || number.hasPrefix("#") }

    /// مخاطبِ هم‌خوان: شمارهٔ کامل → همان؛ وگرنه اولین شماره‌ای که ارقامِ تایپ‌شده را دارد (از ۳ رقم)
    private var match: (name: String, number: String)? {
        let d = number.filter { $0.isNumber }
        guard d.count >= 3, !isUssd else { return nil }
        let tail = String(d.suffix(10))
        var best: (String, String)?
        for c in contacts.items {
            for n in c.numbers {
                let nd = Fmt.latin(n).filter { $0.isNumber }
                if nd.hasSuffix(tail) && tail.count >= 7 { return (c.name, n) }
                if best == nil, nd.contains(d) || nd.replacingOccurrences(of: "98", with: "0", options: .anchored).hasPrefix(d) { best = (c.name, n) }
            }
        }
        return best.map { (name: $0.0, number: $0.1) }
    }

    private func sanitize(_ s: String) -> String { Fmt.latin(s).filter { $0.isNumber || "+*#".contains($0) } }

    private func dial() {
        if number.isEmpty {
            // مثلِ آیفون: دکمهٔ سبز با کادرِ خالی، آخرین شمارهٔ گرفته‌شده را می‌آورد
            if let last = calls.log.first(where: { !$0.incoming }) { number = sanitize(last.number) }
            return
        }
        if isUssd { model.sendUssd(number, sim: lineSel) } else { calls.startCall(number: number, sim: lineSel) }
        number = ""
    }
}

struct KeyButton: View {
    let digit: String
    let letters: String
    let size: CGFloat
    let action: () -> Void
    var onLong: () -> Void = {}
    @State private var pressed = false

    var body: some View {
        VStack(spacing: -2) {
            Text(digit).font(.system(size: digit == "*" ? size * 0.55 : size * 0.45, weight: .regular))
                .offset(y: digit == "*" ? size * 0.07 : 0)
            if !letters.isEmpty {
                Text(letters).font(.system(size: size * 0.125, weight: .bold)).tracking(1.2)
            }
        }
        .foregroundColor(.black)
        .frame(width: size, height: size)
        .background(Circle().fill(pressed ? Color(white: 0.75) : Color.iosKey))
        .contentShape(Circle())
        .onTapGesture { action() }
        .onLongPressGesture(minimumDuration: 0.5, pressing: { p in withAnimation(.easeOut(duration: 0.08)) { pressed = p } }) { onLong() }
    }
}

/// نوارِ کوچکِ «قطع از اندروید» فقط وقتی اتصال نیست (در حالتِ عادی هیچ‌چیز نشان داده نمی‌شود، مثلِ اپِ اصلی)
struct ConnectionPill: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if model.activeKind == nil {
            HStack(spacing: 6) {
                Circle().fill(Color.iosRed).frame(width: 7, height: 7)
                Text("No connection to \(model.paired?.name ?? "Android")").font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color(white: 0.95)))
            .padding(.top, 6)
        }
    }
}

/// پنجرهٔ USSD به شکلِ همان هشدارِ اپراتورِ آیفون (کارت وسطِ صفحه، فیلدِ پاسخ، Cancel/Send یا Dismiss)
struct UssdAlert: View {
    @EnvironmentObject var model: AppModel
    @State private var reply = ""
    @FocusState private var focused: Bool

    var body: some View {
        if model.ussdAlert != nil || model.ussdPending != nil {
            ZStack {
                Color.black.opacity(0.2).ignoresSafeArea()
                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        if model.ussdAlert == nil {
                            ProgressView().padding(.top, 6)
                            Text("Running \(model.ussdPending ?? "")…").font(.system(size: 13)).foregroundColor(.secondary)
                        } else {
                            ScrollView {
                                Text(model.ussdText).font(.system(size: 13)).multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity).textSelection(.enabled)
                            }.frame(maxHeight: 260).fixedSize(horizontal: false, vertical: true)
                            if model.ussdMore {
                                TextField("", text: $reply)
                                    .keyboardType(.phonePad).focused($focused)
                                    .font(.system(size: 13)).padding(.horizontal, 6).frame(height: 26)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white))
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(white: 0.8), lineWidth: 0.5))
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 18)
                    Divider()
                    if model.ussdAlert == nil {
                        Button("Cancel") { model.ussdCancel() }.frame(maxWidth: .infinity, minHeight: 44)
                    } else if model.ussdMore {
                        HStack(spacing: 0) {
                            Button("Cancel") { reply = ""; model.ussdCancel() }.frame(maxWidth: .infinity, minHeight: 44)
                            Divider().frame(height: 44)
                            Button { let t = reply; reply = ""; model.ussdReply(t) } label: { Text("Send").bold() }
                                .frame(maxWidth: .infinity, minHeight: 44).disabled(reply.isEmpty)
                        }
                    } else {
                        Button { model.ussdAlert = nil } label: { Text("Dismiss").bold() }.frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .frame(width: 270)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.97)))
                .onAppear { focused = model.ussdMore }
                .onChange(of: model.ussdMore) { m in if m { reply = ""; focused = true } }
            }
        }
    }
}


/// تراشهٔ خط مثلِ آیفونِ دو‌سیمه («Primary ⌄»): فقط وقتی گوشیِ اندروید بیش از یک سیم‌کارتِ فعال دارد
struct LinePicker: View {
    @Binding var selection: Int?
    var fallback: Int
    @EnvironmentObject var model: AppModel
    var body: some View {
        if model.sims.count >= 2 {
            let cur = selection ?? (fallback >= 0 ? fallback : model.device?.voiceSlot ?? model.sims.first?.slot ?? 0)
            Menu {
                ForEach(model.sims) { s in
                    Button { selection = s.slot } label: {
                        Label("\(model.simName(s.slot))", systemImage: s.slot == cur ? "checkmark" : (s.slot == 0 ? "1.square" : "2.square"))
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: cur == 0 ? "1.square.fill" : "2.square.fill")
                    Text(model.simName(cur)).font(.system(size: 15, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color(white: 0.94)))
                .foregroundColor(.primary)
            }
        }
    }
}
