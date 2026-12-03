import SwiftUI
import UIKit

@main
struct TasbihApp: App {
    init() {
        Kit.setup(app: "tasbih", name: "تسبیح", accent: Theme.primary)
        let std = UINavigationBarAppearance(); std.configureWithDefaultBackground()
        std.titleTextAttributes = [.font: Fa.uiFont(17, bold: true)]; std.largeTitleTextAttributes = [.font: Fa.uiFont(30, bold: true)]
        let edge = UINavigationBarAppearance(); edge.configureWithTransparentBackground()
        edge.titleTextAttributes = std.titleTextAttributes; edge.largeTitleTextAttributes = std.largeTitleTextAttributes
        UINavigationBar.appearance().standardAppearance = std
        UINavigationBar.appearance().scrollEdgeAppearance = edge
        UISegmentedControl.appearance().setTitleTextAttributes([.font: Fa.uiFont(13, bold: true)], for: .normal)
    }
    var body: some Scene {
        WindowGroup {
            Root().rtl().tint(Theme.primary)
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : nil)
        }
    }
}

struct Root: View {
    @State private var tab = Demo.tab
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { CounterView() }.tabItem { Label("تسبیح", systemImage: "circle.grid.3x3.fill") }.tag(0)
            NavigationStack { KhatmView() }.tabItem { Label("ختمِ گروهی", systemImage: "person.3.fill") }.tag(1)
            NavigationStack { StatsView() }.tabItem { Label("آمار", systemImage: "chart.bar.fill") }.tag(2)
        }
    }
}

// MARK: - شمارنده
struct CounterView: View {
    @StateObject private var s = Tasbih.shared
    @StateObject private var k = Khatms.shared
    @State private var picking = false
    @State private var settings = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                KitNoticeBar()
                today
                VStack(spacing: 6) {
                    Text(s.current.arabic).font(.system(size: 26, weight: .semibold, design: .serif)).multilineTextAlignment(.center)
                        .foregroundColor(Theme.text).environment(\.layoutDirection, .rightToLeft)
                    Text(s.current.fa).font(Fa.font(13)).foregroundColor(Theme.muted).multilineTextAlignment(.center)
                    if s.fatemeh { Text("تسبیحاتِ حضرتِ زهرا (س) · مرحلهٔ " + Fa.num(s.fatemehStep + 1) + " از ۳").font(Fa.font(12, bold: true)).foregroundColor(Theme.primary) }
                    if let kh = k.active { Text("برای ختمِ «" + kh.title + "»").font(Fa.font(12, bold: true)).foregroundColor(Color(hex: 0xD97706)) }
                }
                Button { s.tap() } label: {
                    ZStack {
                        Circle().fill(Theme.surface).shadow(color: Theme.primary.opacity(0.2), radius: 20, y: 8)
                        Circle().stroke(Theme.surface2, lineWidth: 16).padding(14)
                        Circle().trim(from: 0, to: s.progress).stroke(Theme.gradient, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                            .rotationEffect(.degrees(-90)).padding(14).animation(.easeOut(duration: 0.2), value: s.progress)
                        VStack(spacing: 4) {
                            Text(Fa.num(s.count)).font(.system(size: 72, weight: .bold, design: .rounded)).foregroundColor(Theme.text)
                            Text("از " + Fa.num(s.target)).font(Fa.font(15)).foregroundColor(Theme.muted)
                            if s.rounds > 0 { Text(Fa.num(s.rounds) + " دور کامل").font(Fa.font(12, bold: true)).foregroundColor(Theme.primary) }
                        }
                    }
                    .frame(width: 280, height: 280)
                    .contentShape(Circle())
                }
                .buttonStyle(Press())
                HStack(spacing: 10) {
                    ActionTile(title: "ذکرها", icon: "list.bullet") { picking = true }
                    ActionTile(title: s.fatemeh ? "پایانِ تسبیحات" : "تسبیحاتِ زهرا", icon: "sparkles") { s.toggleFatemeh() }
                    ActionTile(title: "از نو", icon: "arrow.counterclockwise") { s.reset() }
                }
                AdBanner(placement: "home")
            }.padding(16)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("تسبیح")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { settings = true } label: { Image(systemName: "gearshape") } } }
        .sheet(isPresented: $picking) { DhikrPicker().rtl() }
        .sheet(isPresented: $settings) {
            NavigationStack {
                KitSettingsView(shareText: "تسبیح؛ ذکرشمارِ دیجیتال با ذکرِ روز، تسبیحاتِ حضرت زهرا و ختمِ گروهی، رایگان: https://rahadata.ir/apps/tasbih/") {
                    Section("تنظیمات") {
                        Toggle("لرزش با هر ذکر", isOn: $s.haptic)
                        Toggle("صفحه خاموش نشود", isOn: $s.keepAwake)
                    }
                }
            }.rtl()
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = s.keepAwake }
    }

    private var today: some View {
        let d = Dhikr.ofToday
        return Button { s.select(d) } label: {
            HStack(spacing: 12) {
                Image(systemName: "sun.max.fill").font(.system(size: 20)).foregroundColor(Color(hex: 0xF59E0B))
                VStack(alignment: .leading, spacing: 2) {
                    Text("ذکرِ امروز (" + Fa.date(Date(), "EEEE") + ")").font(Fa.font(12)).foregroundColor(Theme.muted)
                    Text(d.arabic).font(Fa.font(14.5, bold: true)).foregroundColor(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                Text(Fa.num(d.target) + " بار").font(Fa.font(12, bold: true)).foregroundColor(Theme.primary)
            }.card(12)
        }.buttonStyle(Press())
    }
}

struct DhikrPicker: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var s = Tasbih.shared
    @State private var newText = ""
    @State private var newTarget = "100"
    var body: some View {
        NavigationStack {
            List {
                Section("ذکرها") {
                    ForEach(s.all) { d in
                        Button { s.select(d); dismiss() } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.arabic).font(Fa.font(15, bold: true)).foregroundColor(Theme.text)
                                    Text(d.fa).font(Fa.font(12)).foregroundColor(Theme.muted)
                                }
                                Spacer()
                                Text(Fa.num(d.target)).font(Fa.font(13, bold: true)).foregroundColor(Theme.primary)
                                if d.id == s.current.id { Image(systemName: "checkmark").foregroundColor(Theme.primary) }
                            }
                        }
                    }
                    .onDelete { idx in s.removeCustom(idx) }
                }
                Section("ذکرِ دلخواه") {
                    TextField("متنِ ذکر", text: $newText)
                    TextField("تعداد", text: $newTarget).keyboardType(.numberPad)
                    Button("افزودن") {
                        let t = Int(Fa.parse(newTarget) ?? 100)
                        guard !newText.trimmingCharacters(in: .whitespaces).isEmpty, t > 0 else { return }
                        s.addCustom(newText, target: t); newText = ""
                    }
                }
            }
            .font(Fa.font(14))
            .navigationTitle("انتخابِ ذکر").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("بستن") { dismiss() } } }
        }
    }
}

// MARK: - آمار
struct StatsView: View {
    @StateObject private var s = Tasbih.shared
    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    stat("امروز", s.todayTotal)
                    stat("این هفته", s.weekTotal)
                    stat("کلِ ذکرها", s.allTotal)
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section("هفت روزِ اخیر") {
                let days = s.lastDays(7)
                let mx = max(1, days.map(\.1).max() ?? 1)
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                        VStack(spacing: 4) {
                            Text(Fa.num(d.1)).font(Fa.font(10)).foregroundColor(Theme.muted)
                            RoundedRectangle(cornerRadius: 6).fill(Theme.gradient).frame(height: max(4, CGFloat(d.1) / CGFloat(mx) * 120))
                            Text(Fa.date(d.0, "EEEEE")).font(Fa.font(11)).foregroundColor(Theme.muted)
                        }.frame(maxWidth: .infinity)
                    }
                }.frame(height: 170).padding(.vertical, 6)
            }
            Section("بر اساسِ ذکر") {
                ForEach(s.all.filter { s.perDhikr[$0.id, default: 0] > 0 }) { d in
                    HStack { Text(d.arabic).font(Fa.font(14)); Spacer(); Text(Fa.num(s.perDhikr[d.id, default: 0])).font(Fa.font(14, bold: true)).foregroundColor(Theme.primary) }
                }
            }
            Section { AdBanner(placement: "stats") }
        }
        .navigationTitle("آمار")
    }
    private func stat(_ t: String, _ v: Int) -> some View {
        VStack(spacing: 4) {
            Text(Fa.num(v)).font(Fa.font(22, bold: true)).foregroundColor(Theme.primary).minimumScaleFactor(0.6).lineLimit(1)
            Text(t).font(Fa.font(12)).foregroundColor(Theme.muted)
        }.frame(maxWidth: .infinity).card(12)
    }
}
