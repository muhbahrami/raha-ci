import Foundation
import Security
import CryptoKit

enum Keychain {
    static let service = "ir.rahadata.pol"

    static func save(_ data: Data, account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        var a = q
        a[kSecValueData as String] = data
        a[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(a as CFDictionary, nil)
    }

    static func load(account: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func delete(account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

/// کلیدِ ثابتِ آیفون + اطلاعاتِ میزبانِ جفت‌شده (همه در Keychain)
enum PairStore {
    private static let keyAccount = "client.static"
    private static let hostAccount = "paired.host"

    static func clientKey() -> P256.KeyAgreement.PrivateKey {
        if let d = Keychain.load(account: keyAccount), let k = try? P256.KeyAgreement.PrivateKey(rawRepresentation: d) {
            return k
        }
        let k = P256.KeyAgreement.PrivateKey()
        Keychain.save(k.rawRepresentation, account: keyAccount)
        return k
    }

    static func loadHost() -> PairedHost? {
        guard let d = Keychain.load(account: hostAccount) else { return nil }
        return try? JSONDecoder().decode(PairedHost.self, from: d)
    }

    static func saveHost(_ h: PairedHost) {
        if let d = try? JSONEncoder().encode(h) { Keychain.save(d, account: hostAccount) }
    }

    static func forget() {
        Keychain.delete(account: hostAccount)
        Keychain.delete(account: keyAccount)
    }
}

enum Prefs {
    private static let d = UserDefaults.standard
    /// آخرین بازدید از Recents (برای نشانِ تماس‌های بی‌پاسخ)
    static var recentsSeen: Date {
        get { d.object(forKey: "recentsSeen") as? Date ?? .distantPast }
        set { d.set(newValue, forKey: "recentsSeen") }
    }
    static var relayURL: String {
        get { d.string(forKey: "relayURL") ?? "wss://pol.rahadata.ir/r" }
        set { d.set(newValue, forKey: "relayURL") }
    }
    static var manualHostIP: String {
        get { d.string(forKey: "manualHostIP") ?? "" }
        set { d.set(newValue, forKey: "manualHostIP") }
    }
    /// (الف) صدای بی‌صدا
    static var keepAlive: Bool {
        get { d.bool(forKey: "keepAlive") }
        set { d.set(newValue, forKey: "keepAlive") }
    }
    /// (ب) مکانِ کم‌دقت + significant-change
    static var keepAliveLocation: Bool {
        get { d.bool(forKey: "keepAliveLocation") }
        set { d.set(newValue, forKey: "keepAliveLocation") }
    }
    static var lastSmsSync: Int64 {
        get { Int64(d.double(forKey: "lastSmsSync")) }
        set { d.set(Double(newValue), forKey: "lastSmsSync") }
    }
}
