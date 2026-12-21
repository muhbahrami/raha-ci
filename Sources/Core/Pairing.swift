import Foundation

/// محتوای QR: pol://pair?d=<base64url JSON>
struct PairingInfo: Codable, Equatable {
    var v: Int
    var id: String
    var pk: String
    var t: String
    var n: String?
    var p: Int?

    var hostStaticPub: [UInt8]? { B64.decode(pk) }
    var token: [UInt8]? { B64.decode(t) }
    var port: Int { p ?? 47777 }

    static func parse(_ text: String) -> PairingInfo? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: s), comps.scheme == "pol", comps.host == "pair",
              let d = comps.queryItems?.first(where: { $0.name == "d" })?.value,
              let raw = B64.decode(d),
              let info = try? JSONDecoder().decode(PairingInfo.self, from: Data(raw)),
              info.v == 1, info.hostStaticPub?.count == 65, info.token?.count == 16 else { return nil }
        return info
    }
}

/// هر چیزی که برای اتصالِ مجدد لازم است
struct PairedHost: Codable, Equatable {
    var hostId: String
    var name: String
    var hostStaticPub: [UInt8]
    var port: Int
    var pairSecret: [UInt8]?
    var lastIP: String?
}

enum PolBLEInfo {
    /// PSM: ۲ بایتِ big-endian (فصل ۱۲)
    static func parsePSM(_ b: [UInt8]) -> [UInt16] {
        guard b.count >= 2 else { return [] }
        let v = UInt16(b[0]) << 8 | UInt16(b[1])
        return v == 0 ? [] : [v]
    }
}

enum PolWakeLink {
    static let base = "https://pol.rahadata.ir/wake/"
    /// لینکِ PWA ِ اعلانِ پشتیبان (Web Push)
    static func url(pairSecret: [UInt8], base: String = PolWakeLink.base) -> URL? {
        let room = Hex.encode(PolCrypto.relayId(pairSecret: pairSecret))
        let proof = Hex.encode(PolCrypto.relayKey(pairSecret: pairSecret))
        return URL(string: "\(base)#room=\(room)&proof=\(proof)")
    }
}
