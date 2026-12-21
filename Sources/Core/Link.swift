import Foundation
import CryptoKit

enum LinkKind: Int, Comparable {
    case tcp = 0, l2cap = 1, p2p = 2, relay = 3, gatt = 4
    static func < (a: LinkKind, b: LinkKind) -> Bool { a.rawValue < b.rawValue }
    /// GATT فقط سیگنال/پشتیبان است؛ صدا روی آن نمی‌رود
    var carriesAudio: Bool { self != .gatt }
    var title: String {
        switch self {
        case .tcp: return "Wi-Fi"
        case .l2cap: return "Bluetooth"
        case .p2p: return "Direct (Internet)"
        case .relay: return "Internet (Relay)"
        case .gatt: return "Bluetooth LE"
        }
    }
}

enum LinkState: Equatable { case down, connecting, up }

/// انتقالِ بسته‌محور. هر «بسته» همان `len(u16) ‖ body` است. همهٔ callbackها روی صفِ main صدا زده می‌شوند.
protocol Link: AnyObject {
    var kind: LinkKind { get }
    var onState: ((LinkState) -> Void)? { get set }
    var onPacket: (([UInt8]) -> Void)? { get set }
    func open()
    func send(_ packet: [UInt8])
    func close()
}

struct ClientCredentials {
    var staticKey: P256.KeyAgreement.PrivateKey
    var hostStaticPub: [UInt8]
    /// فقط در جفت‌شدن
    var token: [UInt8]?
    var ephemeralForTests: P256.KeyAgreement.PrivateKey? = nil

    var prologue: [UInt8] { Array("pol/1".utf8) + (token ?? []) }
}

/// یک انتقال + handshake + نشستِ رمز (آیفون = آغازگر)
final class PolConnection {
    enum Phase { case idle, awaitingMsg2, established, failed }

    let link: Link
    var kind: LinkKind { link.kind }
    private(set) var phase: Phase = .idle
    private(set) var handshakeHash: [UInt8]?
    private(set) var channel: SecureChannel?
    var lastRx: TimeInterval = 0
    var rtt: TimeInterval?
    var healthySince: TimeInterval?
    private(set) var linkState: LinkState = .down
    private(set) var linkStateChangedAt: TimeInterval = 0
    private(set) var handshakeStartedAt: TimeInterval = 0

    var onEstablished: ((PolConnection) -> Void)?
    var onPlaintext: ((PolConnection, [UInt8]) -> Void)?
    var onClosed: ((PolConnection) -> Void)?
    var clock: () -> TimeInterval = { Date().timeIntervalSince1970 }

    private let creds: ClientCredentials
    private var hs: NoiseHandshake?
    /// مسیرِ مستقیمِ UDP برای صدا (فقط روی نشستِ اینترنتی؛ روی Wi-Fi/بلوتوث لازم نیست)
    private(set) var p2p: P2PPath?
    var p2pAlive: Bool { p2p?.alive ?? false }

    init(link: Link, credentials: ClientCredentials) {
        self.link = link
        self.creds = credentials
    }

    func start() {
        link.onState = { [weak self] st in self?.handleLinkState(st) }
        link.onPacket = { [weak self] p in self?.packet(p) }
        link.open()
    }

    func stop() {
        p2p?.stop(); p2p = nil
        link.onState = nil
        link.onPacket = nil
        link.close()
        phase = .idle
        channel = nil
    }

    private func handleLinkState(_ st: LinkState) {
        linkState = st
        linkStateChangedAt = clock()
        switch st {
        case .up:
            beginHandshake()
        case .down, .connecting:
            if phase != .idle {
                phase = .idle
                p2p?.stop(); p2p = nil
                channel = nil
                hs = nil
                onClosed?(self)
            }
        }
    }

    private func beginHandshake() {
        do {
            let h = NoiseHandshake(initiator: true, s: creds.staticKey, rs: creds.hostStaticPub,
                                   prologue: creds.prologue, ephemeral: creds.ephemeralForTests)
            hs = h
            let m1 = try h.write1()
            phase = .awaitingMsg2
            handshakeStartedAt = clock()
            link.send(be16(m1.count) + m1)
        } catch {
            fail()
        }
    }

    /// اگر میزبان هنوز در اتاق نبود (رله)، handshake با کلیدِ موقتِ تازه دوباره فرستاده می‌شود
    func retryHandshakeIfStale(after: TimeInterval) {
        if phase == .awaitingMsg2, clock() - handshakeStartedAt >= after { beginHandshake() }
    }

    /// لینکِ افتاده را پس از وقفه دوباره باز می‌کند
    func reconnectIfDown(after: TimeInterval) {
        if (linkState == .down || phase == .failed), clock() - linkStateChangedAt >= after {
            linkStateChanged(.connecting)
            link.open()
        }
    }

    private func linkStateChanged(_ st: LinkState) { linkState = st; linkStateChangedAt = clock() }

    private func fail() {
        linkStateChanged(.down)
        phase = .failed
        hs = nil
        link.close()
        onClosed?(self)
    }

    private func packet(_ p: [UInt8]) {
        switch phase {
        case .awaitingMsg2:
            guard let h = hs, p.count > 2 else { return }
            do {
                _ = try h.read2(Array(p[2...]))
                let m3 = try h.write3()
                let (s, r) = h.split()
                link.send(be16(m3.count) + m3)
                handshakeHash = h.h
                channel = SecureChannel(send: s, recv: r)
                hs = nil
                phase = .established
                lastRx = clock()
                if link.kind == .relay, let ch = channel {
                    let path = P2PPath(channel: ch) { [weak self] pt in _ = self?.sendPlaintext(pt) }
                    path.onAudio = { [weak self] pt in guard let self else { return }; self.onPlaintext?(self, pt) }
                    p2p = path; path.start()
                }
                onEstablished?(self)
            } catch {
                // فریمِ کهنهٔ صفِ رله (مثلاً msg2 ِ handshakeِ قبلی): نادیده بگیر و منتظرِ فریمِ بعدی بمان
                if clock() - handshakeStartedAt > 20 { fail() }
            }
        case .established:
            guard let ch = channel else { return }
            if let pt = try? ch.open(p) {
                lastRx = clock()
                // سیگنالِ مسیرِ مستقیم همین‌جا مصرف می‌شود
                if pt.first == 1, pt.count > 12, pt[1...].starts(with: Array("{\"t\":\"p2p.".utf8)) || String(decoding: pt[1...].prefix(40), as: UTF8.self).contains("\"p2p.") {
                    if let j = try? JSONSerialization.jsonObject(with: Data(pt[1...])) as? [String: Any], (j["t"] as? String)?.hasPrefix("p2p.") == true {
                        p2p?.onSignal(j); return
                    }
                }
                onPlaintext?(self, pt)
            }
        default:
            break
        }
    }

    /// صدا: اول مسیرِ مستقیم (اگر زنده)، وگرنه همین نشست
    @discardableResult
    func sendAudioPlaintext(_ pt: [UInt8]) -> Bool {
        if let p = p2p, p.sendAudio(pt) { return true }
        return sendPlaintext(pt)
    }

    @discardableResult
    func sendPlaintext(_ pt: [UInt8]) -> Bool {
        guard phase == .established, let ch = channel, let f = try? ch.seal(pt) else { return false }
        link.send(f)
        return true
    }
}
