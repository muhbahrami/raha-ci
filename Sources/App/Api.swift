import Foundation
import Security

struct ApiError: LocalizedError {
    let code: Int
    let message: String
    var wallet = false          // موجودیِ کیف‌پول کافی نیست
    var need = 0                // ریال
    var errorDescription: String? { message }
}

func errorText(_ error: Error) -> String {
    if let e = error as? ApiError { return e.message }
    if error is CancellationError { return "" }
    return "به سرور وصل نشد؛ اینترنت را بررسی کن."
}

/// شناسهٔ دستگاه در Keychain: با حذف و نصبِ دوباره هم می‌ماند (کیف‌پول = دستگاه).
enum Keychain {
    private static let service = "ir.rasta.tarjome"

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ key: String, _ value: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

struct WalletInfo {
    var balance = 0                      // ریال
    var freeAvailable = false
    var estimates: [String: Int] = [:]   // ریال برای هر نوع کار
    var packages: [(id: String, title: String, rial: Int)] = []
}

struct WalletLine: Identifiable {
    let id = UUID()
    let rial: Int
    let note: String
    let kind: String
    let at: Date?
}

final class Api {
    static let shared = Api()
    static let base = "https://proj.tizbin.org/tarjome"
    private static let appKey = "Nwr61Ow8Bmmzt6Hh8U7EANZ_SU3xezc2"

    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 200
        c.timeoutIntervalForResource = 400
        return URLSession(configuration: c)
    }()

    var deviceId: String {
        if let d = Keychain.get("device") { return d }
        let d = "ios" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        Keychain.set("device", d)
        return d
    }

    private func httpMessage(_ code: Int) -> String {
        switch code {
        case 400: return "درخواست نامعتبر بود. ورودی‌ها را بررسی کن."
        case 401, 403: return "این نسخهٔ برنامه اجازهٔ دسترسی ندارد؛ برنامه را به‌روزرسانی کن."
        case 404: return "این بخش در سرور پیدا نشد؛ برنامه را به‌روزرسانی کن."
        case 429: return "درخواست‌ها خیلی پشت‌سرِهم بود؛ چند لحظه صبر کن."
        case 500...599: return "سرور موقتاً در دسترس نیست؛ کمی بعد دوباره امتحان کن."
        default: return "خطای ارتباط با سرور (\(Fmt.num(code)))"
        }
    }

    /// POST با بدنهٔ JSON؛ شناسهٔ دستگاه همیشه فرستاده می‌شود. خطاها پیامِ فارسی دارند.
    func post(_ path: String, _ body: [String: Any] = [:]) async throws -> [String: Any] {
        var b = body
        if b["device"] == nil { b["device"] = deviceId }
        var req = URLRequest(url: URL(string: Api.base + path)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Api.appKey, forHTTPHeaderField: "X-App-Key")
        req.setValue("ios", forHTTPHeaderField: "X-Platform")
        req.setValue("Tarjome-iOS/" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"), forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: b)
        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: req) } catch {
            if (error as? URLError)?.code == .cancelled { throw CancellationError() }
            if (error as? URLError)?.code == .timedOut { throw ApiError(code: -1, message: "پاسخ از سرور دیر رسید؛ دوباره امتحان کن.") }
            throw ApiError(code: -1, message: "به سرور وصل نشد؛ اینترنت را بررسی کن.")
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if o?["wallet"] as? Bool == true {
            throw ApiError(code: 402, message: o?["error"] as? String ?? "موجودیِ کیف‌پول کافی نیست.", wallet: true,
                           need: (o?["need"] as? NSNumber)?.intValue ?? 0)
        }
        if let e = o?["error"] as? String {
            throw ApiError(code: code, message: e.contains("not found") || e == "unauthorized" ? httpMessage(code) : e)
        }
        guard code < 400, let out = o else { throw ApiError(code: code, message: httpMessage(code)) }
        return out
    }

    private func get(_ path: String) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: Api.base + path)!)
        req.setValue(Api.appKey, forHTTPHeaderField: "X-App-Key")
        let (data, _) = try await session.data(for: req)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    // MARK: - ترجمه

    func translate(_ text: String, src: String, dst: String, style: String) async throws -> [String: Any] {
        try await post("/translate", ["text": text, "src": src, "dst": dst, "style": style])
    }
    func photo(_ jpeg: Data, dst: String, style: String) async throws -> [String: Any] {
        try await post("/photo", ["image": jpeg.base64EncodedString(), "dst": dst, "style": style])
    }
    func voice(_ audio: Data, mime: String, dst: String, style: String) async throws -> [String: Any] {
        try await post("/voice", ["audio": audio.base64EncodedString(), "mime": mime, "dst": dst, "style": style])
    }
    /// سند: PDF یا متنِ بلند → شناسهٔ کار (ترجمه در پس‌زمینهٔ سرور انجام می‌شود).
    func docStart(pdf: Data?, text: String?, name: String, dst: String, style: String) async throws -> (job: String, chars: Int) {
        var b: [String: Any] = ["dst": dst, "style": style, "name": name]
        if let p = pdf { b["pdf"] = p.base64EncodedString() } else { b["text"] = text ?? "" }
        let r = try await post("/doc", b)
        guard let j = r["job"] as? String else { throw ApiError(code: 0, message: "کارِ ترجمه ساخته نشد.") }
        return (j, (r["chars"] as? NSNumber)?.intValue ?? 0)
    }
    func docStatus(_ job: String) async throws -> [String: Any] { try await post("/doc/status", ["job": job]) }
    func ask(question: String, context: String, history: [[String: String]]) async throws -> (String, Int) {
        let r = try await post("/ask", ["question": question, "context": context, "history": history])
        return (r["answer"] as? String ?? "", (r["cost_rial"] as? NSNumber)?.intValue ?? 0)
    }

    // MARK: - کیف‌پول (رها پرداخت)

    func wallet() async throws -> WalletInfo {
        let r = try await post("/wallet")
        var w = WalletInfo()
        w.balance = (r["balance_rial"] as? NSNumber)?.intValue ?? 0
        w.freeAvailable = r["free_available"] as? Bool ?? false
        for (k, v) in r["estimates"] as? [String: Any] ?? [:] { w.estimates[k] = (v as? NSNumber)?.intValue ?? 0 }
        w.packages = (r["packages"] as? [[String: Any]] ?? []).map {
            ($0["id"] as? String ?? "", $0["title"] as? String ?? "", ($0["price_rial"] as? NSNumber)?.intValue ?? 0)
        }
        return w
    }

    func walletHistory() async throws -> [WalletLine] {
        let r = try await post("/wallet/history")
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        return (r["items"] as? [[String: Any]] ?? []).map {
            let s = $0["at"] as? String ?? ""
            return WalletLine(rial: ($0["rial"] as? NSNumber)?.intValue ?? 0, note: $0["note"] as? String ?? "",
                              kind: $0["kind"] as? String ?? "", at: iso.date(from: s) ?? iso2.date(from: s))
        }
    }

    func topup(package: String) async throws -> (url: URL, order: String) {
        let r = try await post("/wallet/topup", ["package": package])
        guard let s = r["pay_url"] as? String, let u = URL(string: s), let o = r["order_id"] as? String else {
            throw ApiError(code: 0, message: "لینکِ پرداخت ساخته نشد.")
        }
        return (u, o)
    }

    func order(_ id: String) async throws -> (status: String, balance: Int) {
        let r = try await post("/wallet/order", ["order_id": id])
        return (r["status"] as? String ?? "pending", (r["balance_rial"] as? NSNumber)?.intValue ?? 0)
    }
}
