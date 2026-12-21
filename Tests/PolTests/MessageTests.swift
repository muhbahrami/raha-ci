import XCTest

final class MessageTests: XCTestCase {
    func roundTrip(_ m: PolMessage, file: StaticString = #filePath, line: UInt = #line) throws {
        let b = try PolCodec.encode(m)
        XCTAssertEqual(b.first, 0x01, file: file, line: line)
        XCTAssertEqual(try PolCodec.decode(b), .control(m), file: file, line: line)
    }

    func testAllControlMessagesRoundTrip() throws {
        try roundTrip(.hello(HelloMsg(v: 1, name: "POCO", caps: ["calls", "sms"])))
        try roundTrip(.state(StateMsg(batt: 80, charging: true, sig: 3, op: "MCI", sims: [SimInfo(slot: 0, label: "A", number: nil)])))
        try roundTrip(.callIn(CallInMsg(id: 1, number: "0912", name: "علی", sim: 0)))
        try roundTrip(.callState(CallStateMsg(id: 1, s: "ringing", reason: nil)))
        try roundTrip(.callAccept(CallIdMsg(id: 1)))
        try roundTrip(.callReject(CallIdMsg(id: 2)))
        try roundTrip(.callEnd(CallIdMsg(id: 3)))
        try roundTrip(.callHold(CallIdMsg(id: 4)))
        try roundTrip(.callDial(CallDialMsg(number: "0912", sim: 1)))
        try roundTrip(.callDtmf(CallDtmfMsg(id: 1, d: "5")))
        try roundTrip(.audioStart(AudioStartMsg(id: 1, codec: 2, mode: "direct")))
        try roundTrip(.audioStop(CallIdMsg(id: 1)))
        try roundTrip(.smsIn(SmsInMsg(id: FlexID("5"), from: "1000", body: "کد 123456", ts: 1_700_000_000_000, sim: 0, otp: "123456")))
        try roundTrip(.smsSend(SmsSendMsg(rid: "r1", to: "0912", body: "سلام", sim: nil)))
        try roundTrip(.smsSent(SmsSentMsg(rid: "r1", ok: false, err: "x")))
        try roundTrip(.smsSync(SmsSyncMsg(since: 5)))
        try roundTrip(.contactsSync(ContactsSyncMsg(since: nil)))
        try roundTrip(.hotspotInfo(HotspotInfoMsg(ssid: "AP", pass: "pw", on: true)))
        try roundTrip(.ping(PingMsg(ts: 9)))
        try roundTrip(.pong(PingMsg(ts: 9)))
    }

    func testTypeNames() throws {
        let b = try PolCodec.encode(.callIn(CallInMsg(id: 1, number: "1", name: nil, sim: nil)))
        let o = try JSONSerialization.jsonObject(with: Data(b[1...])) as! [String: Any]
        XCTAssertEqual(o["t"] as? String, "call.in")
    }

    func testDecodeHostJSONVariants() throws {
        func dec(_ s: String) throws -> PolCodec.Decoded { try PolCodec.decode([0x01] + Array(s.utf8)) }
        // شناسهٔ پیامک عددی
        if case .control(.smsIn(let m)) = try dec(#"{"t":"sms.in","id":42,"from":"1000","body":"b","ts":1,"otp":"1234"}"#) {
            XCTAssertEqual(m.id.value, "42"); XCTAssertEqual(m.otp, "1234")
        } else { XCTFail() }
        // مخاطب با number یا numbers
        if case .control(.contactsBatch(let b)) = try dec(#"{"t":"contacts.batch","items":[{"name":"الف","number":"09"},{"name":"ب","numbers":["1","2"]}],"more":false}"#) {
            XCTAssertEqual(b.items[0].numbers, ["09"]); XCTAssertEqual(b.items[1].numbers, ["1", "2"])
        } else { XCTFail() }
        // نوعِ ناشناخته خطا نیست
        XCTAssertEqual(try dec(#"{"t":"future.thing","x":1}"#), .control(.unknown("future.thing")))
    }

    func testAudioFrameLayout() throws {
        let f = AudioFrame(callId: 0x0102, seq: 0x0304, ts: 0x05060708, codec: 2, payload: [0xAA, 0xBB])
        let b = f.serialize()
        XCTAssertEqual(b, [0x02, 1, 2, 3, 4, 5, 6, 7, 8, 2, 0xAA, 0xBB])
        XCTAssertEqual(try AudioFrame.parse(b), f)
        XCTAssertEqual(try PolCodec.decode(b), .audio(f))
        XCTAssertThrowsError(try AudioFrame.parse([0x02, 0]))
    }

    func testBadInputs() {
        XCTAssertThrowsError(try PolCodec.decode([]))
        XCTAssertThrowsError(try PolCodec.decode([0x09, 1]))
        XCTAssertThrowsError(try PolCodec.decode([0x01] + Array("not json".utf8)))
    }

    func testPairingQRParse() throws {
        let host = Hex.decode(try loadVectors().host_static_pub)!
        let json = #"{"v":1,"id":"abcdef0123456789","pk":"\#(Data(host).base64EncodedString())","t":"\#(Data([UInt8](0..<16)).base64EncodedString())","n":"POCO F5","p":47777}"#
        let url = "pol://pair?d=" + B64.encodeURL(Array(json.utf8))
        let info = try XCTUnwrap(PairingInfo.parse(url))
        XCTAssertEqual(info.n, "POCO F5")
        XCTAssertEqual(info.hostStaticPub, host)
        XCTAssertEqual(info.token, [UInt8](0..<16))
        XCTAssertEqual(info.port, 47777)
        XCTAssertNil(PairingInfo.parse("https://example.com"))
        XCTAssertNil(PairingInfo.parse("pol://pair?d=AAAA"))
    }
}

final class AudioTests: XCTestCase {
    func testPCM16RoundTrip() {
        let pcm: [Int16] = [0, 1, -1, 32767, -32768, 1234]
        let c = PCM16Codec()
        XCTAssertEqual(c.decode(c.encode(pcm)), pcm)
        XCTAssertEqual(c.encode([0x0102]), [0x02, 0x01])   // little-endian
    }

    func testG711Roundtrip() {
        for s in stride(from: -30000, through: 30000, by: 997) {
            let r = G711uCodec.ulawToLinear(G711uCodec.linearToUlaw(Int16(s)))
            XCTAssertLessThanOrEqual(abs(Int(r) - s), max(300, abs(s) / 16))
        }
    }

    private func f(_ n: Int16) -> [Int16] { [Int16](repeating: n, count: 320) }

    func testJitterOrderingAndPriming() {
        var j = JitterBuffer()
        j.push(seq: 1, ts: 320, pcm: f(1), arrival: 0.02)
        j.push(seq: 0, ts: 0, pcm: f(0), arrival: 0.0)
        XCTAssertEqual(j.pop(), .wait)                 // هدف ۶۰ms = ۳ فریم
        j.push(seq: 2, ts: 640, pcm: f(2), arrival: 0.04)
        XCTAssertEqual(j.pop(), .frame(f(0)))
        XCTAssertEqual(j.pop(), .frame(f(1)))
        XCTAssertEqual(j.pop(), .frame(f(2)))
        XCTAssertEqual(j.pop(), .wait)                 // بافر خالی
        XCTAssertEqual(j.underruns, 1)
        XCTAssertEqual(j.extraMs, 40)                  // پیش‌بافر با هدفِ ۴۰ms بزرگ‌تر
        XCTAssertEqual(j.targetMs, 100, accuracy: 1)
    }

    func testJitterLossAndLateDrop() {
        var j = JitterBuffer()
        for s in [0, 1, 3, 4] { j.push(seq: UInt16(s), ts: UInt32(s * 320), pcm: f(Int16(s + 1)), arrival: Double(s) * 0.02) }
        XCTAssertEqual(j.pop(), .frame(f(1)))
        XCTAssertEqual(j.pop(), .frame(f(2)))
        XCTAssertEqual(j.pop(), .lost)                 // seq 2
        XCTAssertEqual(j.concealed, 1)
        XCTAssertEqual(j.pop(), .frame(f(4)))
        j.push(seq: 1, ts: 320, pcm: f(9), arrival: 0.2)   // دیررس
        XCTAssertEqual(j.dropped, 1)
    }

    func testJitterSeqWrap() {
        var j = JitterBuffer()
        var ts: UInt32 = 0xFFFF_FE00
        for s in [UInt16(65534), 65535, 0, 1, 2] {
            j.push(seq: s, ts: ts, pcm: f(Int16(truncatingIfNeeded: s &+ 1)), arrival: 0)
            ts = ts &+ 320
        }
        XCTAssertEqual(j.pop(), .frame(f(-1)))        // 65534+1 به Int16 = -1
        XCTAssertEqual(j.pop(), .frame(f(0)))         // 65535+1 = 0 (UInt16 wrap)
        XCTAssertEqual(j.pop(), .frame(f(1)))
        XCTAssertEqual(j.dropped, 0)
    }

    func testJitterAdaptsToBurstyDelay() {
        // ثابت: هدف همان ۶۰
        var stable = JitterBuffer()
        for i in 0..<100 { stable.push(seq: UInt16(i), ts: UInt32(i * 320), pcm: f(1), arrival: Double(i) * 0.02) }
        XCTAssertEqual(stable.targetMs, 60, accuracy: 1)
        // اوجی: هر فریمِ زوج ۲۰۰ms دیر → هدف بزرگ می‌شود (سقفِ ۵۰۰)
        var bursty = JitterBuffer()
        for i in 0..<100 {
            let delay = i % 2 == 0 ? 0.0 : 0.2
            bursty.push(seq: UInt16(i), ts: UInt32(i * 320), pcm: f(1), arrival: Double(i) * 0.02 + delay)
        }
        XCTAssertGreaterThan(bursty.targetMs, 300)
        XCTAssertLessThanOrEqual(bursty.targetMs, 500)
        XCTAssertGreaterThan(bursty.jitterMs, 80)
    }

    func testLossConcealerFadeOut() {
        var c = LossConcealer()
        c.good([Int16](repeating: 10000, count: 320))
        let l1 = c.lost()
        XCTAssertEqual(l1.count, 320)
        XCTAssertEqual(l1[0], 10000)
        XCTAssertLessThan(abs(Int(l1[319])), 100)       // fade-out ۲۰ms
        XCTAssertGreaterThan(l1[160], 3000)
        XCTAssertEqual(c.lost(), [Int16](repeating: 0, count: 320))   // گم‌شدنِ پیاپی = سکوت
        c.good([Int16](repeating: 5, count: 320))
        XCTAssertEqual(c.lost()[0], 5)
    }
}
