import SwiftUI

@main
struct TarjomeApp: App {
    @AppStorage("appearance") private var appearance = 0      // ۰ خودکار · ۱ روشن · ۲ تیره
    @StateObject private var app = AppModel.shared
    @StateObject private var store = Store.shared

    init() {
        SupportDesk.app = "tarjome"
        SupportDesk.device = { Api.shared.deviceId }
        if !Demo.on { Engage.launch() }   // اسکرین‌شات: بدونِ پنجرهٔ اجازهٔ اعلان
        let ink = UIColor.dynamic(0x0E2236, 0xEAF2FA)
        let bar = UINavigationBarAppearance()
        bar.configureWithTransparentBackground()
        bar.titleTextAttributes = [.font: Theme.uiFont(16, bold: true), .foregroundColor: ink]
        bar.largeTitleTextAttributes = [.font: Theme.uiFont(28, bold: true), .foregroundColor: ink]
        let blur = UINavigationBarAppearance()
        blur.configureWithDefaultBackground()
        blur.titleTextAttributes = bar.titleTextAttributes
        blur.largeTitleTextAttributes = bar.largeTitleTextAttributes
        UINavigationBar.appearance().standardAppearance = blur
        UINavigationBar.appearance().scrollEdgeAppearance = bar
        UINavigationBar.appearance().tintColor = UIColor.dynamic(0x0B5CAD, 0x7DB9F2)
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: Theme.uiFont(15)], for: .normal)
        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        for l in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            l.normal.titleTextAttributes = [.font: Theme.uiFont(10.5)]
            l.selected.titleTextAttributes = [.font: Theme.uiFont(10.5, bold: true)]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
        UISegmentedControl.appearance().setTitleTextAttributes([.font: Theme.uiFont(13, bold: true)], for: .normal)
    }

    private var scheme: ColorScheme? {
        if Demo.dark { return .dark }
        return appearance == 1 ? .light : appearance == 2 ? .dark : nil
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(store)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "fa"))
                .preferredColorScheme(scheme)
                .tint(Theme.primary)
                .onOpenURL { url in
                    if url.scheme == Pay.scheme { NotificationCenter.default.post(name: Pay.didReturn, object: url) }
                }
        }
    }
}

enum MainTab: Hashable { case translate, history, ask }

enum Route: Hashable {
    case item(UUID)
    case doc
    case settings
}

extension View {
    func tarjomeDestinations() -> some View {
        navigationDestination(for: Route.self) { r in
            switch r {
            case .item(let id): ItemView(id: id)
            case .doc: DocTranslateView()
            case .settings: SettingsView()
            }
        }
    }

    func walletToolbar(_ app: AppModel) -> some View {
        toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { app.showWallet = true } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "wallet.pass.fill").font(.system(size: 13))
                        Text(app.walletLoaded ? Fmt.toman(rial: app.wallet.balance) : "کیف‌پول").font(Theme.font(12.5, bold: true))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Theme.surface2))
                }
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @State private var tab: MainTab = Demo.startTab

    var body: some View {
        ZStack(alignment: .top) {
            if let single = Demo.singleScreen {
                single
            } else {
                TabView(selection: $tab) {
                    TranslateView().tabItem { Label("ترجمه", systemImage: "character.bubble.fill") }.tag(MainTab.translate)
                    HistoryTab().tabItem { Label("تاریخچه", systemImage: "clock.arrow.circlepath") }.tag(MainTab.history)
                    AskTab().tabItem { Label("معلمِ زبان", systemImage: "graduationcap.fill") }.tag(MainTab.ask)
                }
            }
            if let t = app.toast {
                Toast(text: t).padding(.top, 8).transition(.move(edge: .top).combined(with: .opacity)).zIndex(2)
            }
        }
        .sheet(isPresented: $app.showWallet) {
            NavigationStack {
                WalletView().toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("بستن") { app.showWallet = false } }
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
        }
        .alert("موجودی کافی نیست", isPresented: Binding(get: { app.lowBalance != nil }, set: { if !$0 { app.lowBalance = nil } })) {
            Button("شارژِ کیف‌پول") { app.lowBalance = nil; app.showWallet = true }
            Button("بعداً", role: .cancel) { app.lowBalance = nil }
        } message: {
            if let e = app.lowBalance, e.need > 0 {
                Text("برای این کار حداکثر \(Fmt.toman(rial: e.need)) لازم است و فقط هزینهٔ واقعی کم می‌شود. موجودیِ فعلی: \(Fmt.toman(rial: app.wallet.balance)).")
            } else {
                Text("برای ادامه، کیف‌پول را شارژ کن. هزینهٔ هر کار به‌اندازهٔ مصرفِ واقعی است.")
            }
        }
        .task { await app.refreshWallet() }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var app: AppModel
    @AppStorage("appearance") private var appearance = 0

    var body: some View {
        Form {
            Section("ترجمه") {
                Picker("سبکِ پیش‌فرض", selection: $store.style) { ForEach(styles) { Text($0.title).tag($0.id) } }
            }
            Section("ظاهر") {
                Picker("تم", selection: $appearance) { Text("خودکار").tag(0); Text("روشن").tag(1); Text("تیره").tag(2) }.pickerStyle(.segmented)
            }
            Section("کیف‌پول") { Button("کیف‌پول و شارژ") { app.showWallet = true } }
            Section {
                Text("متن، عکس و صدا فقط برای ترجمه فرستاده می‌شوند و روی سرور نگه داشته نمی‌شوند (سند حداکثر ۷ روز). تاریخچهٔ ترجمه‌ها فقط روی همین گوشی است.")
                    .font(Theme.font(12)).foregroundColor(Theme.muted)
                NavigationLink(destination: SupportListView()) { Label("پشتیبانی و گزارش مشکل", systemImage: "headphones") }
                EngageToggle()
                if !store.items.isEmpty {
                    Button("پاک کردنِ همهٔ تاریخچه", role: .destructive) { store.items.removeAll() }
                }
            }
        }
        .font(Theme.font(14))
        .navigationTitle("تنظیمات").navigationBarTitleDisplayMode(.inline)
    }
}
