import XCTest
import CryptoKit

struct Vectors: Decodable {
    let host_static_priv, client_static_priv, client_eph_priv, host_eph_priv: String
    let host_static_pub, client_static_pub, token, prologue: String
    let msg1, msg2, msg3, handshake_hash: String
    let client_frame0, host_frame0: String
    let pair_secret, relay_id, relay_key, pair_relay_id: String
}

func loadVectors() throws -> Vectors {
    let url = try XCTUnwrap(Bundle(for: PolCryptoTests.self).url(forResource: "PROTOCOL-VECTORS", withExtension: "json"))
    return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
}

func hx(_ s: String) -> [UInt8] { Hex.decode(s)! }

final class PolCryptoTests: XCTestCase {
    var v: Vectors!
    var sH, sC, eC, eH: P256.KeyAgreement.PrivateKey!

    override func setUpWithError() throws {
        v = try loadVectors()
        sH = try PolCrypto.privateKey(raw: hx(v.host_static_priv))
        sC = try PolCrypto.privateKey(raw: hx(v.client_static_priv))
        eC = try PolCrypto.privateKey(raw: hx(v.client_eph_priv))
        eH = try PolCrypto.privateKey(raw: hx(v.host_eph_priv))
    }

    func testPublicKeys() {
        XCTAssertEqual(Hex.encode(PolCrypto.pub(sH)), v.host_static_pub)
        XCTAssertEqual(Hex.encode(PolCrypto.pub(sC)), v.client_static_pub)
    }

    func testHandshakeMessagesAndHash() throws {
        let prologue = hx(v.prologue)
        XCTAssertEqual(prologue, Array("pol/1".utf8) + hx(v.token))
        let ini = NoiseHandshake(initiator: true, s: sC, rs: PolCrypto.pub(sH), prologue: prologue, ephemeral: eC)
        let res = NoiseHandshake(initiator: false, s: sH, prologue: prologue, ephemeral: eH)
        let m1 = try ini.write1()
        XCTAssertEqual(Hex.encode(m1), v.msg1)
        _ = try res.read1(m1)
        let m2 = try res.write2()
        XCTAssertEqual(Hex.encode(m2), v.msg2)
        _ = try ini.read2(m2)
        let m3 = try ini.write3()
        XCTAssertEqual(Hex.encode(m3), v.msg3)
        _ = try res.read3(m3)
        XCTAssertEqual(res.rs, PolCrypto.pub(sC))
        XCTAssertEqual(Hex.encode(ini.h), v.handshake_hash)
        XCTAssertEqual(ini.h, res.h)
    }

    func testInitiatorAcceptsReferenceMsg2() throws {
        // آغازگر فقط با msg2 ِ مرجع (بدون پاسخ‌دهندهٔ ما) پیش می‌رود
        let ini = NoiseHandshake(initiator: true, s: sC, rs: PolCrypto.pub(sH), prologue: hx(v.prologue), ephemeral: eC)
        _ = try ini.write1()
        _ = try ini.read2(hx(v.msg2))
        XCTAssertEqual(Hex.encode(try ini.write3()), v.msg3)
        XCTAssertEqual(Hex.encode(ini.h), v.handshake_hash)
    }

    func testResponderAcceptsReferenceMsg1And3() throws {
        let res = NoiseHandshake(initiator: false, s: sH, prologue: hx(v.prologue), ephemeral: eH)
        _ = try res.read1(hx(v.msg1))
        XCTAssertEqual(Hex.encode(try res.write2()), v.msg2)
        _ = try res.read3(hx(v.msg3))
        XCTAssertEqual(Hex.encode(res.h), v.handshake_hash)
    }

    func testFramesAndDerivations() throws {
        let ini = NoiseHandshake(initiator: true, s: sC, rs: PolCrypto.pub(sH), prologue: hx(v.prologue), ephemeral: eC)
        let res = NoiseHandshake(initiator: false, s: sH, prologue: hx(v.prologue), ephemeral: eH)
        _ = try res.read1(try ini.write1())
        _ = try ini.read2(try res.write2())
        _ = try res.read3(try ini.write3())
        let (is_, ir) = ini.split()
        let (rs_, rr) = res.split()
        let cli = SecureChannel(send: is_, recv: ir)
        let hos = SecureChannel(send: rs_, recv: rr)
        let f1 = try cli.seal(Array(#"{"t":"hello","v":1}"#.utf8))
        XCTAssertEqual(Hex.encode(f1), v.client_frame0)
        let f2 = try hos.seal(Array(#"{"t":"hello","v":1,"name":"host"}"#.utf8))
        XCTAssertEqual(Hex.encode(f2), v.host_frame0)
        XCTAssertEqual(try hos.open(f1), Array(#"{"t":"hello","v":1}"#.utf8))
        XCTAssertEqual(String(decoding: try cli.open(f2), as: UTF8.self), #"{"t":"hello","v":1,"name":"host"}"#)

        let ps = PolCrypto.pairSecret(handshakeHash: ini.h)
        XCTAssertEqual(Hex.encode(ps), v.pair_secret)
        XCTAssertEqual(Hex.encode(PolCrypto.relayId(pairSecret: ps)), v.relay_id)
        XCTAssertEqual(Hex.encode(PolCrypto.relayKey(pairSecret: ps)), v.relay_key)
        XCTAssertEqual(Hex.encode(PolCrypto.pairRelayId(token: hx(v.token))), v.pair_relay_id)
    }

    func testReferenceFramesDecrypt() throws {
        // با کلیدهای مرجع، فریمِ صفرِ مرجع باز می‌شود
        let ini = NoiseHandshake(initiator: true, s: sC, rs: PolCrypto.pub(sH), prologue: hx(v.prologue), ephemeral: eC)
        _ = try ini.write1(); _ = try ini.read2(hx(v.msg2)); _ = try ini.write3()
        let (s, r) = ini.split()
        let cli = SecureChannel(send: s, recv: r)
        XCTAssertEqual(String(decoding: try cli.open(hx(v.host_frame0)), as: UTF8.self), #"{"t":"hello","v":1,"name":"host"}"#)
    }

    func testWrongPrologueFails() throws {
        let ini = NoiseHandshake(initiator: true, s: sC, rs: PolCrypto.pub(sH), prologue: Array("pol/1".utf8), ephemeral: eC)
        let res = NoiseHandshake(initiator: false, s: sH, prologue: hx(v.prologue), ephemeral: eH)
        XCTAssertThrowsError(try res.read1(try ini.write1()))
    }

    func testTamperedFrameRejected() throws {
        let (a, b) = try pair()
        var f = try a.seal([1, 2, 3, 4])
        f[f.count - 1] ^= 1
        XCTAssertThrowsError(try b.open(f))
    }

    func pair() throws -> (SecureChannel, SecureChannel) {
        let ini = NoiseHandshake(initiator: true, s: sC, rs: PolCrypto.pub(sH), prologue: hx(v.prologue))
        let res = NoiseHandshake(initiator: false, s: sH, prologue: hx(v.prologue))
        _ = try res.read1(try ini.write1()); _ = try ini.read2(try res.write2()); _ = try res.read3(try ini.write3())
        let c = ini.split()
        let h = res.split()
        return (SecureChannel(send: c.send, recv: c.recv), SecureChannel(send: h.send, recv: h.recv))
    }

    func testReplayAndReorder() throws {
        let (a, b) = try pair()
        let frames = try (0..<5).map { try a.seal([UInt8($0)]) }
        XCTAssertEqual(try b.open(frames[3]), [3])         // بی‌ترتیب
        XCTAssertEqual(try b.open(frames[1]), [1])
        XCTAssertThrowsError(try b.open(frames[3])) { XCTAssertEqual($0 as? PolError, .replay) }
        XCTAssertEqual(try b.open(frames[4]), [4])
        XCTAssertEqual(try b.open(frames[0]), [0])
    }

    func testReplayWindowBounds() {
        var w = ReplayWindow()
        XCTAssertTrue(w.isAcceptable(5000)); w.commit(5000)
        XCTAssertTrue(w.isAcceptable(5000 - 1023))
        XCTAssertFalse(w.isAcceptable(5000 - 1024))
        XCTAssertFalse(w.isAcceptable(5000))
        w.commit(7000)
        XCTAssertFalse(w.isAcceptable(5000))   // بیرون از پنجره
        XCTAssertTrue(w.isAcceptable(6500))
    }

    func testPacketReaderChunks() {
        var r = PacketReader()
        let p1: [UInt8] = be16(3) + [1, 2, 3]
        let p2: [UInt8] = be16(2) + [9, 9]
        let all = p1 + p2
        var got = [[UInt8]]()
        for byte in all { got += r.feed([byte]) }
        XCTAssertEqual(got, [p1, p2])
        XCTAssertEqual(r.feed(p1 + p2).count, 2)
    }

    func testSealSizeLimit() throws {
        let (a, _) = try pair()
        XCTAssertNoThrow(try a.seal([UInt8](repeating: 0, count: 6500)))
        XCTAssertThrowsError(try a.seal([UInt8](repeating: 0, count: 6501)))
    }
}
