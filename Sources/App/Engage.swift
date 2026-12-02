// Raha Engage — daily "come back" notifications for our iOS apps (source: /home/rasta/raha-support/ios/Engage.swift; copied into each app).
// Remote push (APNs) needs the signing team's key and Sibapp signs our apps, so these are LOCAL notifications:
// every time the app opens, the next ~30 days are rescheduled from tomorrow on, with texts fetched from our server
// (GET /support/v1/nudges?app=…), cached for offline use. Opening the app daily simply pushes them forward.
import SwiftUI
import UserNotifications

enum Engage {
    private static let d = UserDefaults.standard
    private static let prefix = "engage-"
    static var enabled: Bool {
        get { d.object(forKey: "engage.on") as? Bool ?? true }
        set { d.set(newValue, forKey: "engage.on"); Task { await refresh() } }
    }

    /// Call once per launch (from the App's init).
    static func launch() {
        d.set(d.integer(forKey: "engage.launches") + 1, forKey: "engage.launches")
        Task { await refresh() }
    }

    static func refresh() async {
        let c = UNUserNotificationCenter.current()
        let pending = await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        c.removePendingNotificationRequests(withIdentifiers: pending)
        guard enabled else { return }
        var status = await c.notificationSettings().authorizationStatus
        // ask on the second launch, not the first: by then the user has seen what the app does
        if status == .notDetermined && d.integer(forKey: "engage.launches") >= 2 {
            _ = try? await c.requestAuthorization(options: [.alert, .sound, .badge])
            status = await c.notificationSettings().authorizationStatus
        }
        guard status == .authorized || status == .provisional else { return }
        guard let cfg = await config(), cfg.enabled, !cfg.messages.isEmpty else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let seed = (cal.ordinality(of: .day, in: .era, for: today) ?? 0)
        for (i, day) in cfg.days.prefix(40).enumerated() {
            guard let when = cal.date(byAdding: .day, value: day, to: today) else { continue }
            var comp = cal.dateComponents([.year, .month, .day], from: when)
            comp.hour = cfg.hour; comp.minute = cfg.minute
            let m = cfg.messages[(seed + i) % cfg.messages.count]
            let content = UNMutableNotificationContent()
            content.title = m.title; content.body = m.body; content.sound = .default
            let req = UNNotificationRequest(identifier: prefix + String(day), content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comp, repeats: false))
            try? await c.add(req)
        }
    }

    struct Config: Codable { var enabled: Bool; var hour: Int = 20; var minute: Int = 0; var days: [Int] = []; var messages: [Msg] }
    struct Msg: Codable { var title: String; var body: String }

    private static func config() async -> Config? {
        var c = URLComponents(string: SupportDesk.base + "/v1/nudges")!
        c.queryItems = [URLQueryItem(name: "app", value: SupportDesk.app)]
        if let (data, resp) = try? await URLSession.shared.data(from: c.url!), (resp as? HTTPURLResponse)?.statusCode == 200,
           let cfg = try? JSONDecoder().decode(Config.self, from: data) {
            d.set(data, forKey: "engage.cfg")
            return cfg
        }
        if let data = d.data(forKey: "engage.cfg") { return try? JSONDecoder().decode(Config.self, from: data) }
        return nil
    }
}

/// Settings row: «یادآوری روزانه» on/off (and a hint when iOS notifications are off for the app).
struct EngageToggle: View {
    @State private var on = Engage.enabled
    @State private var denied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $on) { Label("یادآوری و پیشنهاد روزانه", systemImage: "bell.badge") }
                .onChange(of: on) { v in
                    Engage.enabled = v
                    if v { Task {
                        let c = UNUserNotificationCenter.current()
                        if await c.notificationSettings().authorizationStatus == .notDetermined {
                            _ = try? await c.requestAuthorization(options: [.alert, .sound, .badge]); await Engage.refresh()
                        }
                        await check()
                    } }
                }
            if denied && on {
                Button("اعلان‌ها در تنظیمات آیفون خاموش است؛ روشن کنید") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }.font(SupportDesk.font(12))
            }
        }
        .task { await check() }
    }
    func check() async { denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
}
