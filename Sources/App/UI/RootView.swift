import SwiftUI

/// ریشه: ظاهرِ «Phone»ِ آیفون (Favorites · Recents · Contacts · Keypad) + «Messages»، با برچسب‌های انگلیسیِ خودِ iOS
struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var sms: SmsStore
    @EnvironmentObject var calls: CallManager   // صفحهٔ تماس با هر تغییرِ وضعیت دوباره ساخته شود
    @StateObject private var favs = FavoritesStore()
    @StateObject private var nav = NavState()
    @ObservedObject private var plan = PlanService.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if model.paired == nil {
                WelcomeView()
            } else {
                TabView(selection: $nav.tab) {
                    FavoritesView().tabItem { Label("Favorites", systemImage: "star.fill") }.tag(0)
                    RecentsView().tabItem { Label("Recents", systemImage: "clock.fill") }.tag(1)
                        .badge(calls.log.prefix(50).filter { $0.missed && $0.ts > Prefs.recentsSeen }.count)
                    ContactsListView().tabItem { Label("Contacts", systemImage: "person.crop.circle.fill") }.tag(2)
                    KeypadView().tabItem { Label("Keypad", systemImage: "circle.grid.3x3.fill") }.tag(3)
                    MessagesListView().tabItem { Label("Messages", systemImage: "message.fill") }.tag(4)
                        .badge(sms.conversations().reduce(0) { $0 + $1.unread })
                }
                .onChange(of: nav.tab) { t in if t == 1 { Prefs.recentsSeen = Date() } }
            }
        }
        .environmentObject(favs)
        .environmentObject(nav)
        .overlay { UssdAlert() }
        .sheet(isPresented: $model.showPairing) { PairView() }
        .fullScreenCover(isPresented: Binding(get: { plan.locked && calls.current == nil }, set: { _ in })) { PaywallView() }
        .onAppear { plan.refresh() }
        .onChange(of: phase) { p in if p == .active { plan.refresh() } }
        .fullScreenCover(isPresented: Binding(get: { calls.current != nil || calls.lastEnd != nil }, set: { _ in })) {
            InCallView().environmentObject(model.calls)
        }
    }
}

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "phone.circle.fill").font(.system(size: 96)).foregroundColor(.iosGreen)
            Text("Pol").font(.largeTitle.bold())
            Text("Use your Android phone's line on this iPhone — calls, messages and carrier codes, anywhere.")
                .multilineTextAlignment(.center).foregroundColor(.iosSecondary).padding(.horizontal, 32)
            Button { model.showPairing = true } label: {
                Text("Pair with Android").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor)).foregroundColor(.white)
            }.padding(.horizontal, 32)
            Text("Open Pol on the Android phone and scan its QR code.")
                .font(.footnote).foregroundColor(.iosSecondary).multilineTextAlignment(.center).padding(.horizontal, 32)
            Spacer()
        }
    }
}

/// نوارِ وضعیت (فقط در تنظیمات)
struct StatusBanner: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack {
            Circle().fill(model.activeKind == nil ? Color.red : Color.green).frame(width: 10, height: 10)
            Text(model.statusText).font(.footnote)
            Spacer()
            if let s = model.hostState, let b = s.batt { Text("\(b)%").font(.footnote).foregroundColor(.secondary) }
        }
        .padding(.horizontal).padding(.vertical, 8)
    }
}
