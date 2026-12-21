import XCTest

final class OpusTests: XCTestCase {
    /// بستهٔ مرجع از libopus (opuslib): VOIP، ۱۶kHz mono، ۲۰ms، ۲۴kbps — سینوسِ ۴۴۰Hz
    let knownPacket = "489ba35f732dd2333a45d82a5a58d3618ed648e374baec3faf7902015b9a099c0240eb387b1b170b4e223f0a99c981667660"

    func rms(_ x: [Int16]) -> Double { sqrt(x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, x.count))) }

    func testDecodeKnownOpusPacket() throws {
        let c = try XCTUnwrap(OpusCodec())
        let pcm = c.decode(hx(knownPacket))
        XCTAssertEqual(pcm.count, 320)
        XCTAssertGreaterThan(rms(pcm), 500)
    }

    func testEncodeDecodeRoundTrip() throws {
        let enc = try XCTUnwrap(OpusCodec())
        let dec = try XCTUnwrap(OpusCodec())
        var packets = [[UInt8]]()
        for k in 0..<12 {
            let pcm = (0..<320).map { Int16(8000 * sin(2 * Double.pi * 440 * Double(k * 320 + $0) / 16000)) }
            let p = enc.encode(pcm)
            if !p.isEmpty { packets.append(p) }
        }
        XCTAssertGreaterThanOrEqual(packets.count, 8)
        for p in packets { XCTAssertLessThan(p.count, 200) }   // ~۲۴kbps
        var last = [Int16]()
        for p in packets { last = dec.decode(p); XCTAssertEqual(last.count, 320) }
        XCTAssertGreaterThan(rms(last), 1000)
    }

    func testFactoryAndHelloCodecs() throws {
        XCTAssertNotNil(AudioCodecFactory.codec(for: 1))
        XCTAssertEqual(AudioCodecFactory.supportedIds, [1, 2])
        let b = try PolCodec.encode(.hello(HelloMsg(v: 1, name: "iPhone", caps: nil, codecs: AudioCodecFactory.supportedIds)))
        let o = try JSONSerialization.jsonObject(with: Data(b[1...])) as! [String: Any]
        XCTAssertEqual(o["codecs"] as? [Int], [1, 2])
    }

    func testPSMBigEndian() {
        XCTAssertEqual(PolBLEInfo.parsePSM([0x00, 0x81]), [0x81])
        XCTAssertEqual(PolBLEInfo.parsePSM([0x81, 0x00]), [0x8100])
        XCTAssertEqual(PolBLEInfo.parsePSM([0x81]), [])
    }

    func testHostHelloOrderTolerated() throws {
        // state سپس hello؛ و hello با caps/codecs
        func dec(_ s: String) throws -> PolCodec.Decoded { try PolCodec.decode([0x01] + Array(s.utf8)) }
        _ = try dec(#"{"t":"state","batt":50,"charging":false,"sig":3,"op":"x","sims":[]}"#)
        guard case .control(.hello(let h)) = try dec(#"{"t":"hello","v":1,"name":"h","caps":["calls"],"codecs":[1,2]}"#) else { return XCTFail() }
        XCTAssertEqual(h.codecs, [1, 2])
    }
}

final class WakeLinkTests: XCTestCase {
    func testWakeLinkFromVectors() throws {
        let v = try loadVectors()
        let u = try XCTUnwrap(PolWakeLink.url(pairSecret: hx(v.pair_secret)))
        XCTAssertEqual(u.absoluteString, "https://pol.rahadata.ir/wake/#room=\(v.relay_id)&proof=\(v.relay_key)")
        XCTAssertEqual(u.fragment, "room=\(v.relay_id)&proof=\(v.relay_key)")
    }
}
