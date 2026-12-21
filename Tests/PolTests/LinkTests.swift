import XCTest
import CryptoKit

final class TestClock { var t: TimeInterval = 1000 }

final class MockLink: Link {
    let kind: LinkKind
    var onState: ((LinkState) -> Void)?
    var onPacket: (([UInt8]) -> Void)?
    var host: HostSim?
    var isOpen = false
    init(_ k: LinkKind) { kind = k }
    func open() { isOpen = true }
    func send(_ p: [UInt8]) { host?.receive(p) }
    func close() { isOpen = false }
    func up() { onState?(.up) }
    func down() { onState?(.down) }
}

/// میزبانِ شبیه‌سازی‌شده (پاسخ‌دهنده)
final class HostSim {
    let key: P256.KeyAgreement.PrivateKey
    let prologue: [UInt8]
    unowned let link: MockLink
    var hs: NoiseHandshake?
    var chan: SecureChannel?
    var received = [PolMessage]()
    var audio = [AudioFrame]()
    var stage = 0
    var reader = PacketReader()
    var online = true
    var preInject = [[UInt8]]()   // فریم‌های کهنه پیش از msg2 واقعی (صفِ آفلاینِ رله)

    init(key: P256.KeyAgreement.PrivateKey, prologue: [UInt8], link: MockLink) {
        self.key = key; self.prologue = prologue; self.link = link
        link.host = self
    }

    func receive(_ p: [UInt8]) {
        guard online else { return }
        if stage == 0 {
            let h = NoiseHandshake(initiator: false, s: key, prologue: prologue)
            hs = h
            guard (try? h.read1(Array(p[2...]))) != nil, let m2 = try? h.write2() else { return }
            stage = 1
            for x in preInject { link.onPacket?(x) }
            link.onPacket?(be16(m2.count) + m2)
        } else if stage == 1, let h = hs {
            if (try? h.read3(Array(p[2...]))) != nil {
                let s = h.split()
                chan = SecureChannel(send: s.send, recv: s.recv)
                stage = 2
            }
        } else if let ch = chan, let pt = try? ch.open(p), let d = try? PolCodec.decode(pt) {
            switch d {
            case .control(let m):
                received.append(m)
                if case .ping(let pm) = m { send(.pong(pm)) }
            case .audio(let f): audio.append(f)
            default: break
            }
        }
    }

    func send(_ m: PolMessage) {
        guard online, let ch = chan, let b = try? PolCodec.encode(m), let f = try? ch.seal(b) else { return }
        link.onPacket?(f)
    }
    func sendRaw(_ pt: [UInt8]) {
        guard online, let ch = chan, let f = try? ch.seal(pt) else { return }
        link.onPacket?(f)
    }
}

final class LinkManagerTests: XCTestCase {
    let hostKey = P256.KeyAgreement.PrivateKey()
    let clientKey = P256.KeyAgreement.PrivateKey()
    var clock = TestClock()

    func makeManager() -> LinkManager {
        let m = LinkManager()
        let c = clock
        m.clock = { c.t }
        return m
    }

    func connect(_ m: LinkManager, _ kind: LinkKind) -> (MockLink, HostSim, PolConnection) {
        let link = MockLink(kind)
        let host = HostSim(key: hostKey, prologue: Array("pol/1".utf8), link: link)
        let creds = ClientCredentials(staticKey: clientKey, hostStaticPub: PolCrypto.pub(hostKey), token: nil)
        let conn = PolConnection(link: link, credentials: creds)
        m.add(conn)
        conn.start()
        link.up()
        return (link, host, conn)
    }

    func testHandshakeOverLinkAndMessages() {
        let m = makeManager()
        var got = [PolMessage]()
        m.onControl = { msg, _ in got.append(msg) }
        let (_, host, conn) = connect(m, .tcp)
        XCTAssertEqual(conn.phase, .established)
        XCTAssertNotNil(conn.handshakeHash)
        XCTAssertEqual(m.active?.kind, .tcp)
        // hello از آیفون رفته
        XCTAssertTrue(host.received.contains { if case .hello = $0 { return true } else { return false } })
        host.send(.callIn(CallInMsg(id: 7, number: "09120000000", name: nil, sim: 0)))
        XCTAssertEqual(got, [.callIn(CallInMsg(id: 7, number: "09120000000", name: nil, sim: 0))])
        XCTAssertTrue(m.send(.callAccept(CallIdMsg(id: 7))))
        XCTAssertTrue(host.received.contains(.callAccept(CallIdMsg(id: 7))))
    }

    func testPairingPrologueWithToken() {
        let m = makeManager()
        let token = [UInt8](0..<16)
        let link = MockLink(.tcp)
        let host = HostSim(key: hostKey, prologue: Array("pol/1".utf8) + token, link: link)
        let conn = PolConnection(link: link, credentials: ClientCredentials(staticKey: clientKey, hostStaticPub: PolCrypto.pub(hostKey), token: token))
        m.add(conn); conn.start(); link.up()
        XCTAssertEqual(conn.phase, .established)
        XCTAssertEqual(PolCrypto.pairSecret(handshakeHash: conn.handshakeHash!).count, 32)
        _ = host
    }

    func testWrongHostKeyFailsHandshake() {
        let m = makeManager()
        let link = MockLink(.tcp)
        let other = P256.KeyAgreement.PrivateKey()
        _ = HostSim(key: other, prologue: Array("pol/1".utf8), link: link)
        let conn = PolConnection(link: link, credentials: ClientCredentials(staticKey: clientKey, hostStaticPub: PolCrypto.pub(hostKey), token: nil))
        m.add(conn); conn.start(); link.up()
        XCTAssertNotEqual(conn.phase, .established)
        XCTAssertNil(m.active)
    }

    func testFailoverAndHysteresis() {
        let m = makeManager()
        var changes = [LinkKind?]()
        m.onActiveChanged = { changes.append($0) }
        let (_, relayHost, _) = connect(m, .relay)
        XCTAssertEqual(m.active?.kind, .relay)
        let (tcpLink, tcpHost, _) = connect(m, .tcp)
        XCTAssertEqual(m.active?.kind, .relay)            // هنوز hysteresis
        clock.t += 1; m.tick()
        XCTAssertEqual(m.active?.kind, .relay)
        clock.t += 3; m.tick()
        XCTAssertEqual(m.active?.kind, .tcp)              // برگشت به مسیرِ محلی
        XCTAssertTrue(m.send(.callDial(CallDialMsg(number: "1", sim: nil))))
        XCTAssertTrue(tcpHost.received.contains(.callDial(CallDialMsg(number: "1", sim: nil))))
        XCTAssertFalse(relayHost.received.contains(.callDial(CallDialMsg(number: "1", sim: nil))))
        // افتادنِ TCP: بی‌وقفه روی رله
        tcpLink.down()
        XCTAssertEqual(m.active?.kind, .relay)
        XCTAssertTrue(m.send(.callEnd(CallIdMsg(id: 1))))
        XCTAssertTrue(relayHost.received.contains(.callEnd(CallIdMsg(id: 1))))
        XCTAssertEqual(changes, [.relay, .tcp, .relay])
    }

    func testStaleLinkIsReplaced() {
        let m = makeManager()
        let (_, tcpHost, _) = connect(m, .tcp)
        let (_, relayHost, _) = connect(m, .relay)
        XCTAssertEqual(m.active?.kind, .tcp)
        tcpHost.online = false           // سکوتِ بی‌خبر (بدونِ down)
        clock.t += 7; m.tick()           // رله pong می‌دهد، tcp نه
        XCTAssertEqual(m.active?.kind, .relay)
        XCTAssertTrue(m.send(.ping(PingMsg(ts: 1))))
        XCTAssertFalse(relayHost.received.isEmpty)
    }

    func testAudioNotSentOverGatt() {
        let m = makeManager()
        let (_, gattHost, _) = connect(m, .gatt)
        let f = AudioFrame(callId: 1, seq: 1, ts: 0, codec: 2, payload: [1, 2])
        XCTAssertFalse(m.sendAudio(f))
        XCTAssertTrue(gattHost.audio.isEmpty)
        let (_, relayHost, _) = connect(m, .relay)
        XCTAssertTrue(m.sendAudio(f))
        XCTAssertEqual(relayHost.audio, [f])
    }

    func testIncomingAudioDelivered() {
        let m = makeManager()
        var got = [AudioFrame]()
        m.onAudio = { got.append($0) }
        let (_, host, _) = connect(m, .tcp)
        let f = AudioFrame(callId: 9, seq: 3, ts: 640, codec: 2, payload: [UInt8](repeating: 5, count: 640))
        host.sendRaw(f.serialize())
        XCTAssertEqual(got, [f])
    }

    func testStaleFramesBeforeMsg2AreIgnored() {
        let m = makeManager()
        let link = MockLink(.relay)
        let host = HostSim(key: hostKey, prologue: Array("pol/1".utf8), link: link)
        // ۱) بایتِ تصادفی  ۲) msg2 ِ معتبر از handshakeِ قبلی (ephemeral دیگر)
        let junk = [UInt8](repeating: 0xAB, count: 100)
        let old = NoiseHandshake(initiator: false, s: hostKey, prologue: Array("pol/1".utf8))
        let oldIni = NoiseHandshake(initiator: true, s: clientKey, rs: PolCrypto.pub(hostKey), prologue: Array("pol/1".utf8))
        _ = try! old.read1(try! oldIni.write1())
        let stale = try! old.write2()
        host.preInject = [be16(junk.count) + junk, be16(stale.count) + stale]
        let conn = PolConnection(link: link, credentials: ClientCredentials(staticKey: clientKey, hostStaticPub: PolCrypto.pub(hostKey), token: nil))
        m.add(conn); conn.start(); link.up()
        XCTAssertEqual(conn.phase, .established)
        // فریمِ دادهٔ نامعتبر لینک را نمی‌بندد
        link.onPacket?(be16(40) + [UInt8](repeating: 7, count: 40))
        XCTAssertEqual(conn.phase, .established)
        XCTAssertTrue(m.send(.ping(PingMsg(ts: 1))))
    }

    func testHandshakeRetryWhenHostLate() {
        let m = makeManager()
        let link = MockLink(.relay)
        let host = HostSim(key: hostKey, prologue: Array("pol/1".utf8), link: link)
        host.online = false     // میزبان هنوز در اتاق نیست
        let conn = PolConnection(link: link, credentials: ClientCredentials(staticKey: clientKey, hostStaticPub: PolCrypto.pub(hostKey), token: nil))
        m.add(conn); conn.start(); link.up()
        XCTAssertEqual(conn.phase, .awaitingMsg2)
        host.online = true
        clock.t += 7; m.tick()
        XCTAssertEqual(conn.phase, .established)
    }
}

final class DedupeTests: XCTestCase {
    let hostKey = P256.KeyAgreement.PrivateKey()
    let clientKey = P256.KeyAgreement.PrivateKey()
    let clock = TestClock()

    func setup() -> (LinkManager, [(MockLink, HostSim)]) {
        let m = LinkManager()
        let c = clock
        m.clock = { c.t }
        var out = [(MockLink, HostSim)]()
        for k in [LinkKind.tcp, .relay, .gatt] {
            let link = MockLink(k)
            let host = HostSim(key: hostKey, prologue: Array("pol/1".utf8), link: link)
            let conn = PolConnection(link: link, credentials: ClientCredentials(staticKey: clientKey, hostStaticPub: PolCrypto.pub(hostKey), token: nil))
            m.add(conn); conn.start(); link.up()
            out.append((link, host))
        }
        return (m, out)
    }

    func testSameCallInOnThreeSessionsDeliveredOnce() {
        let (m, hosts) = setup()
        var got = [PolMessage]()
        m.onControl = { msg, _ in got.append(msg) }
        let ci = PolMessage.callIn(CallInMsg(id: 5, number: "0912", name: nil, sim: 0))
        for (_, h) in hosts { h.send(ci) }
        XCTAssertEqual(got.count, 1)
        // call.state تکراری (id، حالت) نادیده گرفته می‌شود؛ حالتِ جدید نه
        let st = PolMessage.callState(CallStateMsg(id: 5, s: "ringing", reason: nil))
        for (_, h) in hosts { h.send(st) }
        XCTAssertEqual(got.count, 2)
        let act = PolMessage.callState(CallStateMsg(id: 5, s: "active", reason: nil))
        for (_, h) in hosts { h.send(act) }
        XCTAssertEqual(got.count, 3)
        // audio.start و sms.in
        let au = PolMessage.audioStart(AudioStartMsg(id: 5, codec: 1, mode: nil))
        for (_, h) in hosts { h.send(au) }
        XCTAssertEqual(got.count, 4)
        let sms = PolMessage.smsIn(SmsInMsg(id: FlexID("1"), from: "1000", body: "کد 1234", ts: 77, sim: 0, otp: "1234"))
        for (_, h) in hosts { h.send(sms) }
        XCTAssertEqual(got.count, 5)
        // پیامکِ دیگر با ts متفاوت رد نمی‌شود
        hosts[0].1.send(.smsIn(SmsInMsg(id: FlexID("2"), from: "1000", body: "کد 1234", ts: 78, sim: 0, otp: "1234")))
        XCTAssertEqual(got.count, 6)
    }

    func testNewCallWithReusedIdAfterEnded() {
        let (m, hosts) = setup()
        var calls = 0
        m.onControl = { msg, _ in if case .callIn = msg { calls += 1 } }
        let ci = PolMessage.callIn(CallInMsg(id: 1, number: "1", name: nil, sim: nil))
        hosts[0].1.send(ci); hosts[1].1.send(ci)
        XCTAssertEqual(calls, 1)
        hosts[0].1.send(.callState(CallStateMsg(id: 1, s: "ended", reason: nil)))
        hosts[0].1.send(ci)
        XCTAssertEqual(calls, 2)
    }

    func testAudioMovesToBetterPathMidCall() {
        let m = LinkManager()
        let c = clock
        m.clock = { c.t }
        func add(_ k: LinkKind) -> HostSim {
            let link = MockLink(k)
            let host = HostSim(key: hostKey, prologue: Array("pol/1".utf8), link: link)
            let conn = PolConnection(link: link, credentials: ClientCredentials(staticKey: clientKey, hostStaticPub: PolCrypto.pub(hostKey), token: nil))
            m.add(conn); conn.start(); link.up()
            return host
        }
        let relay = add(.relay)
        let f = AudioFrame(callId: 1, seq: 0, ts: 0, codec: 2, payload: [1])
        XCTAssertTrue(m.sendAudio(f))
        XCTAssertEqual(relay.audio.count, 1)
        let tcp = add(.tcp)
        clock.t += 4; m.tick()                     // hysteresis گذشت
        XCTAssertTrue(m.sendAudio(f))
        XCTAssertEqual(tcp.audio.count, 1)
        XCTAssertEqual(relay.audio.count, 1)
        // صدای ورودی از هر مسیر پذیرفته می‌شود
        var got = 0
        m.onAudio = { _ in got += 1 }
        relay.sendRaw(f.serialize()); tcp.sendRaw(f.serialize())
        XCTAssertEqual(got, 2)
    }
}
