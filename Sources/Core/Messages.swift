import Foundation

/// مقدارِ انعطاف‌پذیر: رشته یا عدد (شناسهٔ پیام‌ها در میزبان ممکن است هر دو باشد)
struct FlexID: Codable, Hashable {
    var value: String
    init(_ v: String) { value = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int64.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(Int64(d)) }
        else { value = "" }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

struct SimInfo: Codable, Equatable { var slot: Int; var label: String?; var number: String? }

struct HelloMsg: Codable, Equatable {
    var v: Int; var name: String?; var caps: [String]?; var codecs: [Int]?
    init(v: Int, name: String?, caps: [String]?, codecs: [Int]? = nil) { self.v = v; self.name = name; self.caps = caps; self.codecs = codecs }
}
struct StateMsg: Codable, Equatable {
    var batt: Int?; var charging: Bool?; var sig: Int?; var op: String?; var sims: [SimInfo]?
}
struct CallInMsg: Codable, Equatable { var id: Int; var number: String; var name: String?; var sim: Int? }
struct CallStateMsg: Codable, Equatable { var id: Int; var s: String; var reason: String?; var ref: String? = nil; var dir: String? = nil; var number: String? = nil }
struct CallIdMsg: Codable, Equatable { var id: Int; var ref: String? = nil }
struct CallDialMsg: Codable, Equatable { var number: String; var sim: Int?; var ref: String? = nil }
struct CallDtmfMsg: Codable, Equatable { var id: Int; var d: String }
struct AudioStartMsg: Codable, Equatable { var id: Int; var codec: Int; var mode: String?; var early: Bool? = nil }
struct SmsInMsg: Codable, Equatable {
    var id: FlexID; var from: String; var body: String; var ts: Int64; var sim: Int?; var otp: String?
    init(id: FlexID, from: String, body: String, ts: Int64, sim: Int? = nil, otp: String? = nil) {
        self.id = id; self.from = from; self.body = body; self.ts = ts; self.sim = sim; self.otp = otp
    }
    // میزبان‌های قدیمی sms.in را بدونِ id می‌فرستادند؛ نبودنِ id نباید پیام را دور بریزد
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        from = try c.decode(String.self, forKey: .from)
        body = (try? c.decode(String.self, forKey: .body)) ?? ""
        ts = (try? c.decode(Int64.self, forKey: .ts)) ?? Int64(Date().timeIntervalSince1970 * 1000)
        sim = try? c.decodeIfPresent(Int.self, forKey: .sim)
        otp = try? c.decodeIfPresent(String.self, forKey: .otp)
        let raw = (try? c.decodeIfPresent(FlexID.self, forKey: .id))??.value ?? ""
        id = FlexID(raw.isEmpty ? "in-\(ts)-\(from.suffix(4))" : raw)
    }
}
/// مسدودسازی روی خودِ اندروید (BlockedNumberContract؛ تماس و پیامک هر دو): op = add | remove | list
/// «Cellular» ِ گوشیِ اندروید: op = get | set | state
struct DevSim: Codable, Equatable, Identifiable { var slot: Int; var subId: Int?; var label: String?; var carrier: String?; var id: Int { slot } }
struct DevMsg: Codable, Equatable {
    var op: String; var airplane: Bool? = nil; var data: Bool? = nil; var wifi: Bool? = nil
    var dataSlot: Int? = nil; var voiceSlot: Int? = nil; var smsSlot: Int? = nil; var sims: [DevSim]? = nil; var err: String? = nil
}
struct BlockMsg: Codable, Equatable { var op: String; var number: String?; var items: [String]? }
struct SmsSendMsg: Codable, Equatable { var rid: String; var to: String; var body: String; var sim: Int? }
struct SmsSentMsg: Codable, Equatable { var rid: String; var ok: Bool; var err: String? }
struct SmsSyncMsg: Codable, Equatable { var since: Int64 }
struct SmsBatchMsg: Codable, Equatable { var items: [SmsInMsg]; var more: Bool? }
struct ContactsSyncMsg: Codable, Equatable { var since: Int64? }
struct ContactItem: Codable, Equatable {
    var name: String
    var numbers: [String]
    init(name: String, numbers: [String]) { self.name = name; self.numbers = numbers }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        if let ns = try? c.decode([String].self, forKey: .numbers) { numbers = ns }
        else if let n = try? c.decode(String.self, forKey: .number) { numbers = [n] }
        else if let n = try? c.decode(String.self, forKey: .phone) { numbers = [n] }
        else { numbers = [] }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(name, forKey: .name)
        try c.encode(numbers, forKey: .numbers)
    }
    enum Keys: String, CodingKey { case name, numbers, number, phone }
}
struct ContactsBatchMsg: Codable, Equatable { var items: [ContactItem]; var more: Bool? }
struct UssdSendMsg: Codable, Equatable { var code: String; var sim: Int?; var rid: String }
struct UssdResultMsg: Codable, Equatable { var rid: String?; var code: String?; var ok: Bool?; var text: String?; var more: Bool? }
struct UssdReplyMsg: Codable, Equatable { var code: String; var text: String; var rid: String }
struct UssdCancelMsg: Codable, Equatable { }
struct HotspotInfoMsg: Codable, Equatable { var ssid: String?; var pass: String?; var on: Bool? }
struct PingMsg: Codable, Equatable { var ts: Int64 }

enum PolMessage: Equatable {
    case hello(HelloMsg)
    case state(StateMsg)
    case callIn(CallInMsg)
    case callState(CallStateMsg)
    case callAccept(CallIdMsg)
    case callReject(CallIdMsg)
    case callEnd(CallIdMsg)
    case callHold(CallIdMsg)
    case callUnhold(CallIdMsg)
    case callDial(CallDialMsg)
    case callDtmf(CallDtmfMsg)
    case audioStart(AudioStartMsg)
    case audioStop(CallIdMsg)
    case smsIn(SmsInMsg)
    case smsSend(SmsSendMsg)
    case smsSent(SmsSentMsg)
    case smsSync(SmsSyncMsg)
    case smsBatch(SmsBatchMsg)
    case contactsSync(ContactsSyncMsg)
    case contactsBatch(ContactsBatchMsg)
    case hotspotInfo(HotspotInfoMsg)
    case ussdSend(UssdSendMsg)
    case ussdResult(UssdResultMsg)
    case ussdReply(UssdReplyMsg)
    case ussdCancel(UssdCancelMsg)
    case block(BlockMsg)
    case dev(DevMsg)
    case ping(PingMsg)
    case pong(PingMsg)
    case unknown(String)

    var typeName: String {
        switch self {
        case .hello: return "hello"
        case .state: return "state"
        case .callIn: return "call.in"
        case .callState: return "call.state"
        case .callAccept: return "call.accept"
        case .callReject: return "call.reject"
        case .callEnd: return "call.end"
        case .callHold: return "call.hold"
        case .callUnhold: return "call.unhold"
        case .callDial: return "call.dial"
        case .callDtmf: return "call.dtmf"
        case .audioStart: return "audio.start"
        case .audioStop: return "audio.stop"
        case .smsIn: return "sms.in"
        case .smsSend: return "sms.send"
        case .smsSent: return "sms.sent"
        case .smsSync: return "sms.sync"
        case .smsBatch: return "sms.batch"
        case .contactsSync: return "contacts.sync"
        case .contactsBatch: return "contacts.batch"
        case .hotspotInfo: return "hotspot.info"
        case .ussdSend: return "ussd.send"
        case .ussdResult: return "ussd.result"
        case .ussdReply: return "ussd.reply"
        case .ussdCancel: return "ussd.cancel"
        case .block: return "block"
        case .dev: return "dev"
        case .ping: return "ping"
        case .pong: return "pong"
        case .unknown(let t): return t
        }
    }
}

/// بایتِ اولِ plaintext: 0x01 JSON، 0x02 صدا، 0x03 بلوک
enum PolCodec {
    static let typeJSON: UInt8 = 0x01
    static let typeAudio: UInt8 = 0x02
    static let typeBlock: UInt8 = 0x03

    static func encode(_ m: PolMessage) throws -> [UInt8] {
        let enc = JSONEncoder()
        func obj<T: Encodable>(_ v: T) throws -> [String: Any] {
            let d = try enc.encode(v)
            return (try JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        }
        var o: [String: Any]
        switch m {
        case .hello(let v): o = try obj(v)
        case .state(let v): o = try obj(v)
        case .callIn(let v): o = try obj(v)
        case .callState(let v): o = try obj(v)
        case .callAccept(let v), .callReject(let v), .callEnd(let v), .callHold(let v), .callUnhold(let v), .audioStop(let v): o = try obj(v)
        case .callDial(let v): o = try obj(v)
        case .callDtmf(let v): o = try obj(v)
        case .audioStart(let v): o = try obj(v)
        case .smsIn(let v): o = try obj(v)
        case .smsSend(let v): o = try obj(v)
        case .smsSent(let v): o = try obj(v)
        case .smsSync(let v): o = try obj(v)
        case .smsBatch(let v): o = try obj(v)
        case .contactsSync(let v): o = try obj(v)
        case .contactsBatch(let v): o = try obj(v)
        case .hotspotInfo(let v): o = try obj(v)
        case .ussdSend(let v): o = try obj(v)
        case .ussdResult(let v): o = try obj(v)
        case .ussdReply(let v): o = try obj(v)
        case .ussdCancel(let v): o = try obj(v)
        case .block(let v): o = try obj(v)
        case .dev(let v): o = try obj(v)
        case .ping(let v), .pong(let v): o = try obj(v)
        case .unknown(let t): o = ["t": t]
        }
        o["t"] = m.typeName
        let data = try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])
        return [typeJSON] + [UInt8](data)
    }

    enum Decoded: Equatable {
        case control(PolMessage)
        case audio(AudioFrame)
        case block([UInt8])
    }

    static func decode(_ pt: [UInt8]) throws -> Decoded {
        guard let first = pt.first else { throw PolError.badFrame }
        switch first {
        case typeJSON:
            let body = Data(pt[1...])
            guard let o = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let t = o["t"] as? String else { throw PolError.badFrame }
            return .control(try decodeControl(type: t, data: body))
        case typeAudio:
            return .audio(try AudioFrame.parse(pt))
        case typeBlock:
            return .block(Array(pt[1...]))
        default:
            throw PolError.badFrame
        }
    }

    private static func decodeControl(type t: String, data: Data) throws -> PolMessage {
        let d = JSONDecoder()
        switch t {
        case "hello": return .hello(try d.decode(HelloMsg.self, from: data))
        case "state": return .state(try d.decode(StateMsg.self, from: data))
        case "call.in": return .callIn(try d.decode(CallInMsg.self, from: data))
        case "call.state": return .callState(try d.decode(CallStateMsg.self, from: data))
        case "call.accept": return .callAccept(try d.decode(CallIdMsg.self, from: data))
        case "call.reject": return .callReject(try d.decode(CallIdMsg.self, from: data))
        case "call.end": return .callEnd(try d.decode(CallIdMsg.self, from: data))
        case "call.hold": return .callHold(try d.decode(CallIdMsg.self, from: data))
        case "call.unhold": return .callUnhold(try d.decode(CallIdMsg.self, from: data))
        case "call.dial": return .callDial(try d.decode(CallDialMsg.self, from: data))
        case "call.dtmf": return .callDtmf(try d.decode(CallDtmfMsg.self, from: data))
        case "audio.start": return .audioStart(try d.decode(AudioStartMsg.self, from: data))
        case "audio.stop": return .audioStop(try d.decode(CallIdMsg.self, from: data))
        case "sms.in": return .smsIn(try d.decode(SmsInMsg.self, from: data))
        case "sms.send": return .smsSend(try d.decode(SmsSendMsg.self, from: data))
        case "sms.sent": return .smsSent(try d.decode(SmsSentMsg.self, from: data))
        case "sms.sync": return .smsSync(try d.decode(SmsSyncMsg.self, from: data))
        case "sms.batch": return .smsBatch(try d.decode(SmsBatchMsg.self, from: data))
        case "contacts.sync": return .contactsSync(try d.decode(ContactsSyncMsg.self, from: data))
        case "contacts.batch": return .contactsBatch(try d.decode(ContactsBatchMsg.self, from: data))
        case "hotspot.info": return .hotspotInfo(try d.decode(HotspotInfoMsg.self, from: data))
        case "ussd.send": return .ussdSend(try d.decode(UssdSendMsg.self, from: data))
        case "ussd.result": return .ussdResult(try d.decode(UssdResultMsg.self, from: data))
        case "ussd.reply": return .ussdReply(try d.decode(UssdReplyMsg.self, from: data))
        case "ussd.cancel": return .ussdCancel(try d.decode(UssdCancelMsg.self, from: data))
        case "dev": return .dev(try d.decode(DevMsg.self, from: data))
        case "block": return .block(try d.decode(BlockMsg.self, from: data))
        case "ping": return .ping(try d.decode(PingMsg.self, from: data))
        case "pong": return .pong(try d.decode(PingMsg.self, from: data))
        default: return .unknown(t)
        }
    }
}

/// فریمِ صدا: 0x02 | callId u16 | seq u16 | ts u32 | codec u8 | payload  (big-endian)
struct AudioFrame: Equatable {
    static let headerSize = 10
    static let codecOpus: UInt8 = 1
    static let codecPCM16: UInt8 = 2
    static let codecG711u: UInt8 = 3

    var callId: UInt16
    var seq: UInt16
    var ts: UInt32
    var codec: UInt8
    var payload: [UInt8]

    func serialize() -> [UInt8] {
        var o: [UInt8] = [PolCodec.typeAudio]
        o += be16(Int(callId))
        o += be16(Int(seq))
        o += [UInt8(ts >> 24 & 0xff), UInt8(ts >> 16 & 0xff), UInt8(ts >> 8 & 0xff), UInt8(ts & 0xff)]
        o.append(codec)
        o += payload
        return o
    }

    static func parse(_ b: [UInt8]) throws -> AudioFrame {
        guard b.count >= headerSize, b[0] == PolCodec.typeAudio else { throw PolError.badFrame }
        let cid = UInt16(b[1]) << 8 | UInt16(b[2])
        let seq = UInt16(b[3]) << 8 | UInt16(b[4])
        let ts = UInt32(b[5]) << 24 | UInt32(b[6]) << 16 | UInt32(b[7]) << 8 | UInt32(b[8])
        return AudioFrame(callId: cid, seq: seq, ts: ts, codec: b[9], payload: Array(b[headerSize...]))
    }
}
