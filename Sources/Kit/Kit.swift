// Raha Tools kit — shared by our free utility apps (source: /home/rasta/raha-tools/ios-kit; copied into each app's Sources/Kit).
// Do not edit inside an app: change it here and re-copy, so every app stays the same.
//
// At launch (App.init):  Kit.setup(app: "<app id>", name: "<Persian name>", accent: Theme.primary)
// Then use:  ToolsApi.get(...) · AdBanner(placement: "home") · KitSettingsView() · Fa.num / Fa.toman / Fa.date ...
import SwiftUI
import UIKit
import Security

enum Kit {
    static var app = ""
    static var name = ""
    static var accent: Color = .accentColor
    static let base = "https://proj.tizbin.org/tools"
    /// true when the UI test / screenshot runner launched us with `-shot <screen>`: no network, sample data, no ads fetch.
    static var demo: Bool { ProcessInfo.processInfo.arguments.contains("-shot") }

    static func setup(app: String, name: String, accent: Color) {
        self.app = app; self.name = name; self.accent = accent
        SupportDesk.app = app
        SupportDesk.device = { Device.id }
        if !demo { Engage.launch(); Task { await Remote.refresh() } }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: Fa.uiFont(30, bold: true)]
        UINavigationBar.appearance().titleTextAttributes = [.font: Fa.uiFont(17, bold: true)]
        UISegmentedControl.appearance().setTitleTextAttributes([.font: Fa.uiFont(13)], for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes([.font: Fa.uiFont(10.5)], for: .normal)
    }

    static var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return v
    }
}

// MARK: - Device id (Keychain: survives reinstall)
enum Device {
    private static let service = "ir.rasta.tools"
    static var id: String {
        if let d = get("device") { return d }
        let d = "ios" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        set("device", d)
        return d
    }
    private static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    private static func set(_ key: String, _ value: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: - API
struct ApiError: LocalizedError {
    let message: String
    let code: Int
    var errorDescription: String? { message }
}

enum ToolsApi {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 600
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func url(_ path: String, _ query: [String: String] = [:]) -> URL {
        var c = URLComponents(string: Kit.base + path)!
        var items = [URLQueryItem(name: "app", value: Kit.app), URLQueryItem(name: "device", value: Device.id)]
        for (k, v) in query.sorted(by: { $0.key < $1.key }) { items.append(URLQueryItem(name: k, value: v)) }
        c.queryItems = items
        return c.url!
    }

    static func data(_ path: String, _ query: [String: String] = [:], method: String = "GET") async throws -> Data {
        var r = URLRequest(url: url(path, query))
        r.httpMethod = method
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: r) } catch {
            throw ApiError(message: "اتصال به اینترنت برقرار نیست یا سرور پاسخ نداد. دوباره امتحان کنید.", code: -1)
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw ApiError(message: msg ?? "خطای سرور (\(Fa.num(code))). کمی بعد دوباره امتحان کنید.", code: code)
        }
        return data
    }

    static func get<T: Decodable>(_ path: String, _ query: [String: String] = [:], as: T.Type = T.self) async throws -> T {
        let d = try await data(path, query)
        do { return try JSONDecoder().decode(T.self, from: d) } catch {
            throw ApiError(message: "پاسخ سرور قابل خواندن نبود. اپ را به‌روز کنید یا کمی بعد امتحان کنید.", code: -2)
        }
    }

    /// Fire-and-forget POST (ad view/click counters).
    static func ping(_ path: String) { Task { _ = try? await data(path, method: "POST") } }
}

// MARK: - Remote config (notice / latest version / ads), refreshed on launch
@MainActor
final class Remote: ObservableObject {
    static let shared = Remote()
    @Published var ads: AdsResponse?
    @Published var notice: String?
    @Published var latest: String?
    @Published var updateURL: String?

    struct Config: Decodable { let notice: String?; let latest: String?; let update_url: String?; let ads: AdsResponse? }

    static func refresh() async {
        guard let c = try? await ToolsApi.get("/v1/config", ["v": Kit.version], as: Config.self) else { return }
        shared.ads = c.ads; shared.notice = c.notice; shared.latest = c.latest; shared.updateURL = c.update_url
    }

    var updateAvailable: Bool {
        guard let l = latest, !l.isEmpty else { return false }
        return l.compare(Kit.version, options: .numeric) == .orderedDescending
    }
}

// MARK: - Persian formatting
enum Fa {
    static let locale = Locale(identifier: "fa_IR")
    static func font(_ s: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Vazirmatn-Bold" : "Vazirmatn-Regular", size: s, relativeTo: s > 20 ? .title2 : .body)
    }
    static func uiFont(_ s: CGFloat, bold: Bool = false) -> UIFont {
        UIFont(name: bold ? "Vazirmatn-Bold" : "Vazirmatn-Regular", size: s) ?? .systemFont(ofSize: s)
    }
    private static let intF: NumberFormatter = { let f = NumberFormatter(); f.locale = locale; f.numberStyle = .decimal; f.maximumFractionDigits = 0; return f }()
    private static let plainF: NumberFormatter = { let f = NumberFormatter(); f.locale = locale; f.usesGroupingSeparator = false; f.maximumFractionDigits = 0; return f }()
    /// 1234567 → «۱٬۲۳۴٬۵۶۷»
    static func num(_ n: Int) -> String { intF.string(from: NSNumber(value: n)) ?? "\(n)" }
    static func num(_ d: Double, digits: Int = 0) -> String {
        let f = NumberFormatter(); f.locale = locale; f.numberStyle = .decimal
        f.minimumFractionDigits = 0; f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: d)) ?? "\(d)"
    }
    /// digits only, no separators (years, codes): 1405 → «۱۴۰۵»
    static func plain(_ n: Int) -> String { plainF.string(from: NSNumber(value: n)) ?? "\(n)" }
    static func toman(_ n: Double) -> String { num(n) + " تومان" }
    /// Persian/Arabic digits → ASCII, separators removed (for parsing typed amounts)
    static func ascii(_ s: String) -> String {
        var out = ""
        for ch in s {
            if let v = "۰۱۲۳۴۵۶۷۸۹".firstIndex(of: ch) { out += String("۰۱۲۳۴۵۶۷۸۹".distance(from: "۰۱۲۳۴۵۶۷۸۹".startIndex, to: v)) }
            else if let v = "٠١٢٣٤٥٦٧٨٩".firstIndex(of: ch) { out += String("٠١٢٣٤٥٦٧٨٩".distance(from: "٠١٢٣٤٥٦٧٨٩".startIndex, to: v)) }
            else if ch == "٫" { out += "." }
            else if ch == "," || ch == "٬" || ch == "،" || ch == " " { continue }
            else { out.append(ch) }
        }
        return out
    }
    static func parse(_ s: String) -> Double? { Double(ascii(s)) }
    /// Every Latin digit inside a string → Persian (for mixed text)
    static func digits(_ s: String) -> String {
        String(s.map { ch in
            if let v = ch.wholeNumberValue, ch.isASCII { return Array("۰۱۲۳۴۵۶۷۸۹")[v] }
            return ch
        })
    }

    static let persianCal: Calendar = { var c = Calendar(identifier: .persian); c.locale = locale; c.timeZone = .current; return c }()   // همان منطقهٔ زمانیِ گوشی، هم‌خوان با Calendar.current ِ منطقِ اپ
    static func date(_ d: Date, _ format: String = "EEEE d MMMM yyyy") -> String {
        let f = DateFormatter(); f.calendar = persianCal; f.locale = locale; f.timeZone = persianCal.timeZone; f.dateFormat = format
        return f.string(from: d)
    }
    static func time(_ d: Date) -> String { date(d, "HH:mm") }
    static func ago(_ d: Date) -> String {
        let s = Int(Date().timeIntervalSince(d))
        if s < 60 { return "لحظاتی پیش" }
        if s < 3600 { return num(s / 60) + " دقیقه پیش" }
        if s < 86400 { return num(s / 3600) + " ساعت پیش" }
        return num(s / 86400) + " روز پیش"
    }
    static func bytes(_ b: Int64) -> String {
        let f = ByteCountFormatter(); f.allowedUnits = [.useKB, .useMB, .useGB]; f.countStyle = .file
        return digits(f.string(fromByteCount: b))
    }
    static func duration(_ sec: Int) -> String {
        let h = sec / 3600, m = (sec % 3600) / 60, s = sec % 60
        return h > 0 ? digits(String(format: "%d:%02d:%02d", h, m, s)) : digits(String(format: "%d:%02d", m, s))
    }
}

// MARK: - Small shared views
struct KitError: View {
    let text: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.system(size: 34)).foregroundColor(.secondary)
            Text(text).font(Fa.font(14)).multilineTextAlignment(.center).foregroundColor(.secondary)
            if let retry { Button(action: retry) { Text("تلاش دوباره").font(Fa.font(14, bold: true)) }.buttonStyle(.borderedProminent).tint(Kit.accent) }
        }
        .padding(24).frame(maxWidth: .infinity)
    }
}

/// Banner at the top of a screen when the server announces something or a newer version exists.
struct KitNoticeBar: View {
    @ObservedObject var remote = Remote.shared
    var body: some View {
        VStack(spacing: 8) {
            if let n = remote.notice, !n.isEmpty {
                Text(n).font(Fa.font(12.5)).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.15)))
            }
            if remote.updateAvailable {
                Button {
                    if let u = URL(string: remote.updateURL ?? "") { UIApplication.shared.open(u) }
                } label: {
                    Label("نسخهٔ تازه‌تر " + Fa.digits(remote.latest ?? "") + " آمده؛ به‌روزرسانی کنید", systemImage: "arrow.down.app")
                        .font(Fa.font(12.5, bold: true)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Kit.accent.opacity(0.15)))
                }
            }
        }
    }
}

/// «تنظیمات و پشتیبانی» — every app shows this (as a tab or a sheet). Extra app-specific rows go in `content`.
struct KitSettingsView<Content: View>: View {
    let content: Content
    var shareText: String?
    init(shareText: String? = nil, @ViewBuilder content: () -> Content) { self.content = content(); self.shareText = shareText }
    var body: some View {
        List {
            content
            Section("پشتیبانی") {
                NavigationLink { SupportListView() } label: { Label("تیکت‌های پشتیبانی", systemImage: "lifepreserver") }
                Text("سؤال، مشکل یا پیشنهادتان را با ثبت تیکت بفرستید؛ پاسخ همین‌جا می‌آید.").font(Fa.font(12)).foregroundColor(.secondary)
            }
            Section("اعلان‌ها") { EngageToggle() }
            Section {
                if let shareText {
                    ShareLink(item: shareText) { Label("معرفی به دوستان", systemImage: "square.and.arrow.up") }
                }
                HStack {
                    Label("نسخه", systemImage: "info.circle")
                    Spacer()
                    Text(Fa.digits(Kit.version)).foregroundColor(.secondary)
                }
            } footer: {
                Text(Kit.name + " — رایگان، ساخت رها").font(Fa.font(11.5)).frame(maxWidth: .infinity).padding(.top, 8)
            }
        }
        .font(Fa.font(14.5))
        .navigationTitle("تنظیمات و پشتیبانی")
    }
}
extension KitSettingsView where Content == EmptyView {
    init(shareText: String? = nil) { self.init(shareText: shareText) { EmptyView() } }
}
