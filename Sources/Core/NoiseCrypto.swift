import Foundation
import CryptoKit

/// Noise_XK_P256_AESGCM_SHA256 — مطابقِ docs/pol_proto.py
enum PolCrypto {
    static let protocolName = Array("Noise_XK_P256_AESGCM_SHA256".utf8)

    static func sha(_ d: [UInt8]) -> [UInt8] { Array(SHA256.hash(data: d)) }

    static func hmac(_ key: [UInt8], _ data: [UInt8]) -> [UInt8] {
        Array(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key)))
    }

    /// HKDF نویز: temp=HMAC(ck,ikm); o1=HMAC(temp,01); o2=HMAC(temp,o1‖02); o3=HMAC(temp,o2‖03)
    static func hkdf(_ ck: [UInt8], _ ikm: [UInt8], _ n: Int) -> [[UInt8]] {
        let t = hmac(ck, ikm)
        let o1 = hmac(t, [1])
        let o2 = hmac(t, o1 + [2])
        let o3 = hmac(t, o2 + [3])
        return Array([o1, o2, o3][0..<n])
    }

    static func nonceBytes(_ n: UInt64) -> [UInt8] { [0, 0, 0, 0] + be64(n) }

    /// خروجی: ciphertext ‖ tag(16)
    static func aeadEncrypt(key: [UInt8], counter: UInt64, ad: [UInt8], plaintext: [UInt8]) throws -> [UInt8] {
        let nonce = try AES.GCM.Nonce(data: nonceBytes(counter))
        let box = try AES.GCM.seal(plaintext, using: SymmetricKey(data: key), nonce: nonce, authenticating: ad)
        return Array(box.ciphertext) + Array(box.tag)
    }

    static func aeadDecrypt(key: [UInt8], counter: UInt64, ad: [UInt8], ciphertext: [UInt8]) throws -> [UInt8] {
        guard ciphertext.count >= 16 else { throw PolError.badLength }
        let nonce = try AES.GCM.Nonce(data: nonceBytes(counter))
        let ct = Array(ciphertext[0..<(ciphertext.count - 16)])
        let tag = Array(ciphertext[(ciphertext.count - 16)...])
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag)
        return Array(try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: ad))
    }

    static func privateKey(raw: [UInt8]) throws -> P256.KeyAgreement.PrivateKey {
        try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(raw))
    }

    static func pub(_ k: P256.KeyAgreement.PrivateKey) -> [UInt8] { Array(k.publicKey.x963Representation) }

    static func dh(_ priv: P256.KeyAgreement.PrivateKey, _ pubBytes: [UInt8]) throws -> [UInt8] {
        let p = try P256.KeyAgreement.PublicKey(x963Representation: Data(pubBytes))
        let ss = try priv.sharedSecretFromKeyAgreement(with: p)
        return ss.withUnsafeBytes { Array($0) }
    }

    // مشتق‌های جفت‌شدن
    static func pairSecret(handshakeHash h: [UInt8]) -> [UInt8] { hkdf(h, Array("pol/pair-secret".utf8), 1)[0] }
    static func relayId(pairSecret: [UInt8]) -> [UInt8] { Array(hmac(pairSecret, Array("pol/relay-id".utf8))[0..<16]) }
    static func relayKey(pairSecret: [UInt8]) -> [UInt8] { hmac(pairSecret, Array("pol/relay-key".utf8)) }
    static func pairRelayId(token: [UInt8]) -> [UInt8] { Array(hmac(token, Array("pol/pair-relay".utf8))[0..<16]) }
    static func pairRelayKey(token: [UInt8]) -> [UInt8] { hmac(token, Array("pol/pair-relay-key".utf8)) }
}

enum PolError: Error, Equatable {
    case badLength, badState, replay, badFrame, handshakeFailed, notEstablished
}

final class CipherState {
    private(set) var key: [UInt8]?
    var n: UInt64 = 0
    init(key: [UInt8]? = nil) { self.key = key }

    func encrypt(ad: [UInt8], _ pt: [UInt8]) throws -> [UInt8] {
        guard let k = key else { return pt }
        let c = try PolCrypto.aeadEncrypt(key: k, counter: n, ad: ad, plaintext: pt)
        n += 1
        return c
    }

    func decrypt(ad: [UInt8], _ ct: [UInt8]) throws -> [UInt8] {
        guard let k = key else { return ct }
        let p = try PolCrypto.aeadDecrypt(key: k, counter: n, ad: ad, ciphertext: ct)
        n += 1
        return p
    }
}

/// XK:  <- s ... -> e,es ; <- e,ee ; -> s,se
final class NoiseHandshake {
    let initiator: Bool
    let s: P256.KeyAgreement.PrivateKey
    private(set) var rs: [UInt8]?
    private var e: P256.KeyAgreement.PrivateKey?
    private var re: [UInt8]?
    private let eFixed: P256.KeyAgreement.PrivateKey?
    private(set) var h: [UInt8]
    private var ck: [UInt8]
    private var cs = CipherState()

    init(initiator: Bool, s: P256.KeyAgreement.PrivateKey, rs: [UInt8]? = nil,
         prologue: [UInt8], ephemeral: P256.KeyAgreement.PrivateKey? = nil) {
        self.initiator = initiator
        self.s = s
        self.rs = rs
        self.eFixed = ephemeral
        var h0 = PolCrypto.protocolName
        h0 += [UInt8](repeating: 0, count: 32 - h0.count)
        self.h = h0
        self.ck = h0
        mixHash(prologue)
        mixHash(initiator ? (rs ?? []) : PolCrypto.pub(s))
    }

    private func mixHash(_ d: [UInt8]) { h = PolCrypto.sha(h + d) }
    private func mixKey(_ ikm: [UInt8]) {
        let o = PolCrypto.hkdf(ck, ikm, 2)
        ck = o[0]
        cs = CipherState(key: o[1])
    }
    private func encHash(_ pt: [UInt8]) throws -> [UInt8] {
        let c = try cs.encrypt(ad: h, pt)
        mixHash(c)
        return c
    }
    private func decHash(_ ct: [UInt8]) throws -> [UInt8] {
        let p = try cs.decrypt(ad: h, ct)
        mixHash(ct)
        return p
    }
    private func makeE() -> [UInt8] {
        let k = eFixed ?? P256.KeyAgreement.PrivateKey()
        e = k
        return PolCrypto.pub(k)
    }

    // آغازگر (آیفون)
    func write1(_ payload: [UInt8] = []) throws -> [UInt8] {
        guard initiator, let rs = rs else { throw PolError.badState }
        let ep = makeE()
        mixHash(ep)
        mixKey(try PolCrypto.dh(e!, rs))
        return ep + (try encHash(payload))
    }
    func read2(_ m: [UInt8]) throws -> [UInt8] {
        guard initiator, let e = e, m.count >= 65 + 16 else { throw PolError.badState }
        // اتمی: اگر فریم کهنه/نامعتبر بود، حالتِ handshake دست‌نخورده می‌ماند
        let sh = h, sck = ck, sre = re
        let scs = CipherState(key: cs.key)
        scs.n = cs.n
        do {
            let r = Array(m[0..<65])
            re = r
            mixHash(r)
            mixKey(try PolCrypto.dh(e, r))
            return try decHash(Array(m[65...]))
        } catch {
            h = sh; ck = sck; re = sre; cs = scs
            throw error
        }
    }
    func write3(_ payload: [UInt8] = []) throws -> [UInt8] {
        guard initiator, let re = re else { throw PolError.badState }
        let sc = try encHash(PolCrypto.pub(s))
        mixKey(try PolCrypto.dh(s, re))
        return sc + (try encHash(payload))
    }

    // پاسخ‌دهنده (میزبان) — برای تست و شبیه‌ساز
    func read1(_ m: [UInt8]) throws -> [UInt8] {
        guard !initiator, m.count >= 65 + 16 else { throw PolError.badState }
        let r = Array(m[0..<65])
        re = r
        mixHash(r)
        mixKey(try PolCrypto.dh(s, r))
        return try decHash(Array(m[65...]))
    }
    func write2(_ payload: [UInt8] = []) throws -> [UInt8] {
        guard !initiator, let re = re else { throw PolError.badState }
        let ep = makeE()
        mixHash(ep)
        mixKey(try PolCrypto.dh(e!, re))
        return ep + (try encHash(payload))
    }
    func read3(_ m: [UInt8]) throws -> [UInt8] {
        guard !initiator, let e = e, m.count >= 65 + 16 + 16 else { throw PolError.badState }
        let r = try decHash(Array(m[0..<(65 + 16)]))
        rs = r
        mixKey(try PolCrypto.dh(e, r))
        return try decHash(Array(m[(65 + 16)...]))
    }

    /// (send, recv)
    func split() -> (send: CipherState, recv: CipherState) {
        let o = PolCrypto.hkdf(ck, [], 2)
        let a = CipherState(key: o[0]), b = CipherState(key: o[1])
        return initiator ? (a, b) : (b, a)
    }
}
