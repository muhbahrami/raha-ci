import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// مسیرِ مستقیمِ UDP برای صدا (هم‌پروتکل با P2pPath ِ اندروید):
/// STUN (newapp:3478) برای آدرسِ عمومی + آدرس‌های محلی → «p2p.offer» از راهِ نشستِ رمزشده → hole punching با پروب‌های رمزشده.
/// هر دیتاگرام = یک فریمِ SecureChannel ِ همان نشست (AEAD + شمارندهٔ صریح)، پس فقط همتای واقعی فریمِ معتبر می‌سازد.
/// تا وقتی مسیر زنده نیست (۳٫۵ ثانیه بی‌پاسخ)، صدا روی همان نشستِ اصلی (رله) می‌ماند.
final class P2PPath {
    private let ch: SecureChannel
    private let ctl: ([UInt8]) -> Void
    var onAudio: (([UInt8]) -> Void)?
    var onUp: (() -> Void)?

    private let q = DispatchQueue(label: "pol.p2p")
    private let lock = NSLock()
    private var fd: Int32 = -1
    private var readSrc: DispatchSourceRead?
    private var timer: DispatchSourceTimer?
    private var running = false

    private var _remote: sockaddr_in?
    private var _lastRx: TimeInterval = 0
    private var cands: [sockaddr_in] = []
    private var myCands: [String] = []
    private var stunTx: [UInt8] = []
    private var lastOffer: TimeInterval = 0
    private var lastProbe: TimeInterval = 0
    private var lastKeep: TimeInterval = 0
    private var probeSent: [UInt64: TimeInterval] = [:]
    private(set) var rttMs: Int = -1

    let stunHost: String
    let stunPort: UInt16

    init(channel: SecureChannel, control: @escaping ([UInt8]) -> Void, stunHost: String = "94.184.19.65", stunPort: UInt16 = 3478) {
        ch = channel; ctl = control; self.stunHost = stunHost; self.stunPort = stunPort
    }

    private static func now() -> TimeInterval { Date().timeIntervalSince1970 }

    var alive: Bool {
        lock.lock(); defer { lock.unlock() }
        return running && _remote != nil && P2PPath.now() - _lastRx < 3.5
    }

    func start() {
        q.async { [weak self] in self?.open() }
    }

    func stop() {
        q.async { [weak self] in
            guard let self else { return }
            self.running = false
            self.timer?.cancel(); self.timer = nil
            self.readSrc?.cancel(); self.readSrc = nil
            if self.fd >= 0 { close(self.fd); self.fd = -1 }
        }
    }

    // MARK: راه‌اندازی
    private func open() {
        let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard s >= 0 else { return }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = INADDR_ANY
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard ok == 0 else { close(s); return }
        _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK)
        fd = s; running = true
        let src = DispatchSource.makeReadSource(fileDescriptor: s, queue: q)
        src.setEventHandler { [weak self] in self?.drain() }
        src.resume(); readSrc = src
        myCands = localCandidates()
        sendStun()
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + .milliseconds(150), repeating: .milliseconds(150))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume(); timer = t
        // اگر STUN جواب نداد هم بعد از ۱ ثانیه با آدرس‌های محلی پیشنهاد بده
        q.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, self.lastOffer == 0 { self.sendOffer() } }
    }

    private func tick() {
        guard running else { return }
        let t = P2PPath.now()
        let isAlive = alive
        if !isAlive, !cands.isEmpty, t - lastProbe > 0.15 { cands.forEach { probe($0) }; lastProbe = t }
        if isAlive, t - lastKeep > 1, let r = remoteAddr() { probe(r); lastKeep = t }
        if !isAlive, t - lastOffer > 5 { sendStun(); sendOffer() }
    }

    private func remoteAddr() -> sockaddr_in? { lock.lock(); defer { lock.unlock() }; return _remote }

    // MARK: سیگنال
    private func sendOffer() {
        guard !myCands.isEmpty else { return }
        lastOffer = P2PPath.now()
        let j: [String: Any] = ["t": "p2p.offer", "c": myCands]
        if let d = try? JSONSerialization.data(withJSONObject: j) {
            let msg = [UInt8(1)] + [UInt8](d)
            DispatchQueue.main.async { [ctl] in ctl(msg) }
        }
    }

    /// «p2p.offer» از همتا (از راهِ نشستِ رمزشده)
    func onSignal(_ json: [String: Any]) {
        guard (json["t"] as? String) == "p2p.offer", let list = json["c"] as? [String] else { return }
        q.async { [weak self] in
            guard let self else { return }
            self.cands = list.compactMap { P2PPath.parse($0) }
            if !self.alive { self.sendOffer() }
        }
    }

    // MARK: ارسال
    private func sendTo(_ data: [UInt8], _ to: sockaddr_in) {
        guard fd >= 0 else { return }
        var a = to
        _ = data.withUnsafeBytes { buf in
            withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, buf.baseAddress, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            } }
        }
    }

    private func probe(_ to: sockaddr_in, ack: UInt64 = 0) {
        let nonce = ack != 0 ? ack : (UInt64.random(in: 1...UInt64(Int64.max)))
        if ack == 0 { probeSent[nonce] = P2PPath.now(); if probeSent.count > 64 { probeSent.removeAll() } }
        var pt: [UInt8] = [3, ack != 0 ? 1 : 0]
        for i in 0..<8 { pt.append(UInt8(truncatingIfNeeded: nonce >> (8 * (7 - UInt64(i))))) }
        if let d = try? ch.seal(pt) { sendTo(d, to) }
    }

    /// true اگر روی مسیرِ مستقیم فرستاده شد
    func sendAudio(_ pt: [UInt8]) -> Bool {
        guard alive, let r = remoteAddr(), let d = try? ch.seal(pt) else { return false }
        q.async { [weak self] in self?.sendTo(d, r) }
        return true
    }

    // MARK: دریافت
    private func drain() {
        var buf = [UInt8](repeating: 0, count: 2048)
        while true {
            var from = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = buf.withUnsafeMutableBytes { b in
                withUnsafeMutablePointer(to: &from) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, b.baseAddress, 2048, 0, $0, &len) } }
            }
            if n <= 0 { return }
            handle(Array(buf[0..<n]), from)
        }
    }

    private func handle(_ d: [UInt8], _ from: sockaddr_in) {
        // پاسخِ STUN
        if d.count >= 20, d[0] == 0x01, d[1] == 0x01, d[4] == 0x21, d[5] == 0x12, d[6] == 0xA4, d[7] == 0x42 {
            if Array(d[8..<20]) == stunTx, let m = P2PPath.xorMapped(d) { if !myCands.contains(m) { myCands.append(m) }; sendOffer() }
            return
        }
        guard d.count >= 26, let pt = try? ch.open(d), !pt.isEmpty else { return }
        switch pt[0] {
        case 3:
            guard pt.count >= 10 else { return }
            var nonce: UInt64 = 0
            for i in 0..<8 { nonce = nonce << 8 | UInt64(pt[2 + i]) }
            lock.lock()
            let first = _remote == nil
            _remote = from; _lastRx = P2PPath.now()
            lock.unlock()
            if pt[1] == 0 { probe(from, ack: nonce) }
            else if let t0 = probeSent.removeValue(forKey: nonce) { rttMs = Int((P2PPath.now() - t0) * 1000) }
            if first { DispatchQueue.main.async { [weak self] in self?.onUp?() } }
        case 2:
            lock.lock(); if _remote == nil { _remote = from }; _lastRx = P2PPath.now(); lock.unlock()
            DispatchQueue.main.async { [weak self] in self?.onAudio?(pt) }
        default:
            break
        }
    }

    // MARK: STUN و آدرس‌ها
    private func sendStun() {
        guard let dst = P2PPath.parse("\(stunHost):\(stunPort)") else { return }
        var tx = [UInt8](repeating: 0, count: 12)
        for i in 0..<12 { tx[i] = UInt8.random(in: 0...255) }
        stunTx = tx
        let req: [UInt8] = [0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42] + tx
        sendTo(req, dst)
    }

    private static func xorMapped(_ d: [UInt8]) -> String? {
        var o = 20
        while o + 4 <= d.count {
            let type = Int(d[o]) << 8 | Int(d[o + 1]); let len = Int(d[o + 2]) << 8 | Int(d[o + 3])
            if type == 0x0020, len >= 8, o + 12 <= d.count, d[o + 5] == 1 {
                let port = (Int(d[o + 6]) << 8 | Int(d[o + 7])) ^ 0x2112
                let ck: [UInt8] = [0x21, 0x12, 0xA4, 0x42]
                let ip = (0..<4).map { String(d[o + 8 + $0] ^ ck[$0]) }.joined(separator: ".")
                return "\(ip):\(port)"
            }
            o += 4 + ((len + 3) & ~3)
        }
        return nil
    }

    private func localCandidates() -> [String] {
        var out = [String]()
        var port: UInt16 = 0
        var a = sockaddr_in(); var l = socklen_t(MemoryLayout<sockaddr_in>.size)
        if withUnsafeMutablePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &l) } }) == 0 {
            port = UInt16(bigEndian: a.sin_port)
        }
        var ifs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifs) == 0, let first = ifs else { return out }
        defer { freeifaddrs(ifs) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let i = p {
            let f = Int32(i.pointee.ifa_flags)
            if let sa = i.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), f & IFF_UP != 0, f & IFF_LOOPBACK == 0 {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !ip.hasPrefix("169.254.") { out.append("\(ip):\(port)") }
                }
            }
            p = i.pointee.ifa_next
        }
        return out
    }

    static func parse(_ s: String) -> sockaddr_in? {
        guard let i = s.lastIndex(of: ":"), let port = UInt16(s[s.index(after: i)...]) else { return nil }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_port = port.bigEndian
        guard inet_pton(AF_INET, String(s[..<i]), &a.sin_addr) == 1 else { return nil }
        return a
    }
}
