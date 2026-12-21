import Foundation

/// جمع‌کنندهٔ جریانِ بایتی به بسته‌های `len(u16 BE) ‖ body`
struct PacketReader {
    private var buf = [UInt8]()
    static let maxBody = 65535

    /// بسته‌های کامل (با پیشوندِ طول) را برمی‌گرداند
    mutating func feed(_ bytes: [UInt8]) -> [[UInt8]] {
        buf += bytes
        var out = [[UInt8]]()
        var off = 0
        while buf.count - off >= 2 {
            let n = Int(buf[off]) << 8 | Int(buf[off + 1])
            if buf.count - off - 2 < n { break }
            out.append(Array(buf[off..<(off + 2 + n)]))
            off += 2 + n
        }
        if off > 0 { buf.removeFirst(off) }
        return out
    }

    mutating func reset() { buf.removeAll() }
}

/// پنجرهٔ لغزندهٔ ضدِ ریپلی (۱۰۲۴ تایی)
struct ReplayWindow {
    static let size: UInt64 = 1024
    private var highest: UInt64 = 0
    private var any = false
    private var seen = Set<UInt64>()

    func isAcceptable(_ ctr: UInt64) -> Bool {
        if !any { return true }
        if ctr > highest { return true }
        if highest - ctr >= ReplayWindow.size { return false }
        return !seen.contains(ctr)
    }

    /// پس از رمزگشاییِ موفق صدا زده می‌شود
    mutating func commit(_ ctr: UInt64) {
        if !any || ctr > highest { highest = ctr; any = true }
        seen.insert(ctr)
        if seen.count > Int(ReplayWindow.size) * 2 {
            let floor = highest >= ReplayWindow.size ? highest - ReplayWindow.size + 1 : 0
            seen = seen.filter { $0 >= floor }
        }
    }
}

/// نشستِ رمزِ پس از handshake: فریمِ داده = len ‖ ctr(u64) ‖ AEAD(pt)، AAD خالی
final class SecureChannel {
    static let maxPlaintext = 6500
    private let sendKey: [UInt8]
    private let recvKey: [UInt8]
    private var sendCtr: UInt64
    private var window = ReplayWindow()
    private let lock = NSLock()

    init(send: CipherState, recv: CipherState) {
        sendKey = send.key ?? []
        recvKey = recv.key ?? []
        sendCtr = send.n
    }

    func seal(_ pt: [UInt8]) throws -> [UInt8] {
        guard pt.count <= SecureChannel.maxPlaintext else { throw PolError.badLength }
        lock.lock()
        let ctr = sendCtr
        sendCtr += 1
        lock.unlock()
        let ct = try PolCrypto.aeadEncrypt(key: sendKey, counter: ctr, ad: [], plaintext: pt)
        let body = be64(ctr) + ct
        return be16(body.count) + body
    }

    /// فریمِ کامل با پیشوندِ طول
    func open(_ frame: [UInt8]) throws -> [UInt8] {
        guard frame.count >= 2 + 8 + 16 else { throw PolError.badFrame }
        let n = Int(frame[0]) << 8 | Int(frame[1])
        guard frame.count >= 2 + n, n >= 8 + 16 else { throw PolError.badFrame }
        let body = Array(frame[2..<(2 + n)])
        let ctr = readBE64(body, 0)
        lock.lock()
        let ok = window.isAcceptable(ctr)
        lock.unlock()
        guard ok else { throw PolError.replay }
        let pt = try PolCrypto.aeadDecrypt(key: recvKey, counter: ctr, ad: [], ciphertext: Array(body[8...]))
        lock.lock()
        window.commit(ctr)
        lock.unlock()
        return pt
    }
}
