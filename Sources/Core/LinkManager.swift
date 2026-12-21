import Foundation

/// چند انتقالِ هم‌زمان؛ بهترینِ سالم را برمی‌گزیند و بی‌وقفه عوض می‌کند (فصل ۱۰.۱)
final class LinkManager {
    var clock: () -> TimeInterval = { Date().timeIntervalSince1970 }
    /// مسیرِ برتر باید این‌قدر سالم بماند تا ترافیک به آن برگردد
    var hysteresis: TimeInterval = 3
    /// بدونِ دریافتِ هیچ‌چیز در این مدت، مسیر ناسالم است
    var staleAfter: TimeInterval = 6

    private(set) var connections: [PolConnection] = []
    private(set) var active: PolConnection?
    private var deduper = EventDeduper()

    var onControl: ((PolMessage, LinkKind) -> Void)?
    var onAudio: ((AudioFrame) -> Void)?
    var onBlock: (([UInt8]) -> Void)?
    var onActiveChanged: ((LinkKind?) -> Void)?
    /// وقتی handshakeِ جفت‌شدن موفق شد (pair_secret)
    var onEstablished: ((PolConnection) -> Void)?

    func add(_ c: PolConnection) {
        connections.removeAll { $0 === c }
        c.clock = clock
        c.onEstablished = { [weak self] conn in
            guard let self = self else { return }
            conn.healthySince = self.clock()
            self.sendHello(on: conn)
            self.evaluate()
            self.onEstablished?(conn)
        }
        c.onPlaintext = { [weak self] conn, pt in self?.received(conn, pt) }
        c.onClosed = { [weak self] _ in self?.evaluate() }
        connections.append(c)
    }

    func remove(kind: LinkKind) {
        for c in connections where c.kind == kind { c.stop() }
        connections.removeAll { $0.kind == kind }
        evaluate()
    }

    func stopAll() {
        for c in connections { c.stop() }
        connections.removeAll()
        evaluate()
    }

    private func sendHello(on c: PolConnection) {
        let m = PolMessage.hello(HelloMsg(v: 1, name: "iPhone", caps: ["calls", "sms"], codecs: AudioCodecFactory.supportedIds))
        if let b = try? PolCodec.encode(m) { c.sendPlaintext(b) }
    }

    func isHealthy(_ c: PolConnection) -> Bool {
        c.phase == .established && clock() - c.lastRx <= staleAfter
    }

    /// انتخابِ مسیر. فراخوانی پس از هر رویداد و هر tick
    @discardableResult
    func evaluate() -> PolConnection? {
        let now = clock()
        for c in connections {
            if isHealthy(c) { if c.healthySince == nil { c.healthySince = now } } else { c.healthySince = nil }
        }
        let healthy = connections.filter { isHealthy($0) }.sorted { $0.kind < $1.kind }
        var next: PolConnection? = active
        if let cur = active, isHealthy(cur) {
            if let best = healthy.first, best.kind < cur.kind,
               let since = best.healthySince, now - since >= hysteresis {
                next = best
            }
        } else {
            next = healthy.first
        }
        if next !== active {
            active = next
            onActiveChanged?(next?.kind)
        }
        return active
    }

    func tick() {
        let ts = Int64(clock() * 1000)
        for c in connections where c.phase == .established {
            if let b = try? PolCodec.encode(.ping(PingMsg(ts: ts))) { c.sendPlaintext(b) }
        }
        for c in connections { c.retryHandshakeIfStale(after: 6); c.reconnectIfDown(after: 4) }
        evaluate()
    }

    private func received(_ c: PolConnection, _ pt: [UInt8]) {
        guard let d = try? PolCodec.decode(pt) else { return }
        switch d {
        case .control(let m):
            switch m {
            case .ping(let p):
                if let b = try? PolCodec.encode(.pong(p)) { c.sendPlaintext(b) }
            case .pong(let p):
                c.rtt = max(0, clock() - Double(p.ts) / 1000)
            default:
                if deduper.isDuplicate(m, now: clock()) { break }
                onControl?(m, c.kind)
            }
        case .audio(let f): onAudio?(f)
        case .block(let b): onBlock?(b)
        }
        evaluate()
    }

    /// آیا صدا روی مسیرِ مستقیمِ UDP می‌رود؟ (برای تشخیص)
    var p2pAlive: Bool { connections.contains { $0.p2pAlive } }

    @discardableResult
    func send(_ m: PolMessage) -> Bool {
        guard let b = try? PolCodec.encode(m) else { return false }
        return sendRaw(b, needsAudio: false)
    }

    @discardableResult
    func sendAudio(_ f: AudioFrame) -> Bool { sendRaw(f.serialize(), needsAudio: true) }

    private func sendRaw(_ b: [UInt8], needsAudio: Bool) -> Bool {
        evaluate()
        var order = [PolConnection]()
        if let a = active { order.append(a) }
        order += connections.filter { $0 !== active && isHealthy($0) }.sorted { $0.kind < $1.kind }
        let already = order
        order += connections.filter { c in !already.contains { $0 === c } && c.phase == .established }
        for c in order where !needsAudio || c.kind.carriesAudio {
            if needsAudio ? c.sendAudioPlaintext(b) : c.sendPlaintext(b) { return true }
        }
        return false
    }
}
