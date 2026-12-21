import SwiftUI

/// صفحهٔ تماس با چیدمانِ iOS 17+: نام بالا، وضعیت/زمان، شبکهٔ ۶تایی (speaker · FaceTime · mute / add · end · keypad).
/// نگه‌داشتنِ طولانیِ mute = hold (همان رفتارِ آیفون).
struct InCallView: View {
    @EnvironmentObject var calls: CallManager
    @State private var showKeypad = false
    @State private var typed = ""
    @State private var now = Date()
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { g in
            content(b: min(80, (g.size.width - 140) / 3))
        }
        .environment(\.layoutDirection, .leftToRight)
        .onReceive(tick) { now = $0 }
    }

    private var background: some View {
        LinearGradient(colors: [Color(red: 0.20, green: 0.22, blue: 0.27), Color(red: 0.07, green: 0.08, blue: 0.10)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text(subtitle).font(.system(size: 17)).foregroundColor(.white.opacity(0.7)).monospacedDigit()
            Text(showKeypad && !typed.isEmpty ? typed : title)
                .font(.system(size: 34, weight: .regular)).foregroundColor(.white)
                .lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 24)
        }
    }

    private func endButton(_ b: CGFloat) -> some View {
        Button { calls.endCurrent() } label: {
            Image(systemName: "phone.down.fill").font(.system(size: b * 0.4)).foregroundColor(.white)
                .frame(width: b, height: b).background(Circle().fill(Color.iosRed))
        }
    }

    private func bottomBar(_ b: CGFloat) -> some View {
        ZStack {
            if showKeypad {
                HStack {
                    Spacer()
                    Button("Hide") { showKeypad = false; typed = "" }.font(.system(size: 17)).foregroundColor(.white).padding(.trailing, 40)
                }
                endButton(b)
            }
        }.frame(height: b)
    }

    @ViewBuilder private func controls(_ b: CGFloat) -> some View {
        if showKeypad { keypad(b) } else { grid(b) }
    }

    private func content(b: CGFloat) -> some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header.padding(.top, 56)
                Spacer()
                controls(b)
                Spacer().frame(height: 22)
                bottomBar(b)
                Spacer().frame(height: 50)
            }
        }
    }

    private var call: CallManager.Active? { calls.current }
    private var title: String {
        if let c = call { return c.name ?? Fmt.number(c.number) }
        return calls.lastEnd?.name ?? Fmt.number(calls.lastEnd?.number ?? "")
    }
    private var subtitle: String {
        guard let c = call else { return calls.lastEnd?.text ?? "Call Ended" }
        if c.state == "held" { return "On Hold" }
        if let t = c.connectedAt { let s = Int(now.timeIntervalSince(t)); return String(format: "%d:%02d", s / 60, s % 60) }
        return c.incoming ? "connecting…" : "calling \(numberLabel(c.number))…"
    }

    private func grid(_ b: CGFloat) -> some View {
        VStack(spacing: 24) {
            HStack(spacing: 30) {
                btn("speaker.wave.2.fill", "speaker", on: calls.speaker, b) { calls.toggleSpeaker() }
                btn("video.fill", "FaceTime", on: false, enabled: false, b) {}
                btn("mic.slash.fill", calls.held ? "hold" : "mute", on: calls.muted || calls.held, b) { calls.toggleMute() }
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in calls.toggleHold() })
            }
            HStack(spacing: 30) {
                btn("person.badge.plus", "add", on: false, enabled: false, b) {}
                VStack(spacing: 8) {
                    endButton(b)
                    Text("end").font(.system(size: 13, weight: .medium)).foregroundColor(.white)
                }
                btn("circle.grid.3x3.fill", "keypad", on: false, b) { showKeypad = true }
            }
        }
    }

    private func keypad(_ b: CGFloat) -> some View {
        let rows: [[(String, String)]] = [[("1", ""), ("2", "A B C"), ("3", "D E F")], [("4", "G H I"), ("5", "J K L"), ("6", "M N O")],
                                          [("7", "P Q R S"), ("8", "T U V"), ("9", "W X Y Z")], [("*", ""), ("0", "+"), ("#", "")]]
        return VStack(spacing: 14) {
            ForEach(0..<4, id: \.self) { r in
                HStack(spacing: 30) {
                    ForEach(0..<3, id: \.self) { c in
                        let k = rows[r][c]
                        InCallKey(digit: k.0, letters: k.1, size: b) { typed += k.0; Haptic.dtmf(k.0); calls.dtmf(k.0) }
                    }
                }
            }
        }
    }

    private func btn(_ icon: String, _ label: String, on: Bool, enabled: Bool = true, _ b: CGFloat, _ act: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Button(action: act) {
                Image(systemName: icon).font(.system(size: b * 0.36))
                    .foregroundColor(on ? .black : .white)
                    .frame(width: b, height: b)
                    .background(Circle().fill(on ? Color.white : Color.white.opacity(enabled ? 0.2 : 0.08)))
            }.disabled(!enabled)
            Text(label).font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(enabled ? 1 : 0.4))
        }
    }
}

struct InCallKey: View {
    let digit: String
    let letters: String
    let size: CGFloat
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: -2) {
                Text(digit).font(.system(size: size * 0.45))
                if !letters.isEmpty { Text(letters).font(.system(size: size * 0.125, weight: .bold)).tracking(1.2) }
            }
            .foregroundColor(.white).frame(width: size, height: size).background(Circle().fill(Color.white.opacity(0.2)))
        }
    }
}
