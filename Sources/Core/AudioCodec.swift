import Foundation

/// کدکِ صدا. فعلاً PCM16 (codec=2)؛ Opus (codec=1) جایگزین‌پذیر است.
protocol AudioCodec {
    var codecId: UInt8 { get }
    /// ۳۲۰ نمونه (۲۰ms در ۱۶kHz) → payload
    func encode(_ pcm: [Int16]) -> [UInt8]
    func decode(_ payload: [UInt8]) -> [Int16]
}

/// PCM16 mono 16kHz، little-endian
struct PCM16Codec: AudioCodec {
    var codecId: UInt8 { AudioFrame.codecPCM16 }
    func encode(_ pcm: [Int16]) -> [UInt8] {
        var o = [UInt8]()
        o.reserveCapacity(pcm.count * 2)
        for s in pcm {
            let u = UInt16(bitPattern: s)
            o.append(UInt8(u & 0xff))
            o.append(UInt8(u >> 8))
        }
        return o
    }
    func decode(_ payload: [UInt8]) -> [Int16] {
        var o = [Int16]()
        o.reserveCapacity(payload.count / 2)
        var i = 0
        while i + 1 < payload.count {
            o.append(Int16(bitPattern: UInt16(payload[i]) | UInt16(payload[i + 1]) << 8))
            i += 2
        }
        return o
    }
}

/// G.711 µ-law (۸kHz روی BLE) — فقط رمزگشایی و ۸→۱۶k با تکرار؛ TODO: رمزگذاری و فیلتر
struct G711uCodec: AudioCodec {
    var codecId: UInt8 { AudioFrame.codecG711u }
    func encode(_ pcm: [Int16]) -> [UInt8] {
        var o = [UInt8]()
        var i = 0
        while i < pcm.count {
            o.append(G711uCodec.linearToUlaw(pcm[i]))
            i += 2   // کاهشِ ۱۶k→۸k (بدونِ فیلتر)
        }
        return o
    }
    func decode(_ payload: [UInt8]) -> [Int16] {
        var o = [Int16]()
        o.reserveCapacity(payload.count * 2)
        for b in payload {
            let s = G711uCodec.ulawToLinear(b)
            o.append(s); o.append(s)
        }
        return o
    }
    static func ulawToLinear(_ u: UInt8) -> Int16 {
        let x = ~u
        let sign = x & 0x80
        let exponent = Int((x >> 4) & 0x07)
        let mantissa = Int(x & 0x0f)
        var sample = ((mantissa << 3) + 0x84) << exponent
        sample -= 0x84
        return Int16(sign != 0 ? -sample : sample)
    }
    static func linearToUlaw(_ s: Int16) -> UInt8 {
        let bias = 0x84, clip = 32635
        var v = Int(s)
        let sign: Int = v < 0 ? 0x80 : 0
        if v < 0 { v = -v }
        if v > clip { v = clip }
        v += bias
        var exponent = 7
        var mask = 0x4000
        while exponent > 0 && (v & mask) == 0 { exponent -= 1; mask >>= 1 }
        let mantissa = (v >> (exponent + 3)) & 0x0f
        return UInt8(~(sign | (exponent << 4) | mantissa) & 0xff)
    }
}

enum AudioCodecFactory {
    private static let opusAvailable: Bool = OpusCodec() != nil
    /// کدک‌هایی که اعلام می‌کنیم (۱=Opus، ۲=PCM16)
    static var supportedIds: [Int] { opusAvailable ? [1, 2] : [2] }

    /// نمونهٔ تازه (Opus حالت دارد؛ هر تماس یک نمونه)
    static func codec(for id: UInt8) -> AudioCodec? {
        switch id {
        case AudioFrame.codecPCM16: return PCM16Codec()
        case AudioFrame.codecG711u: return G711uCodec()
        case AudioFrame.codecOpus: return OpusCodec()
        default: return nil
        }
    }
}

/// نتیجهٔ pop هر ۲۰ms
enum JitterResult: Equatable {
    case frame([Int16])
    case lost        // فریمِ گم‌شده: PLC
    case wait        // در حالِ پیش‌بافر / بافر خالی: سکوت
}

/// jitter buffer تطبیقی: seq/ts unwrap، jitter مثلِ RFC 3550 (EMA با ۱/۱۶ از |Δtransit|)،
/// هدف = clamp(60 + 4×jitter + extra, 60..500) میلی‌ثانیه؛ با خالی‌شدن، ۴۰ms به extra اضافه و دوباره پیش‌بافر.
struct JitterBuffer {
    static let frameMs = 20.0
    let minMs: Double
    let maxMs: Double
    private var frames = [Int64: [Int16]]()
    private var next: Int64?
    private var highest: Int64?
    private var lastSeq16: UInt16?
    private var tsLastExt: Int64 = 0
    private var lastTs: UInt32?
    private var prevTransit: Double?
    private var playing = false
    private(set) var jitterMs = 0.0
    private(set) var extraMs = 0.0
    private(set) var dropped = 0
    private(set) var concealed = 0
    private(set) var underruns = 0
    private(set) var received = 0

    init(minMs: Double = 60, maxMs: Double = 500) {
        self.minMs = minMs
        self.maxMs = maxMs
    }

    var count: Int { frames.count }
    var targetMs: Double { min(maxMs, max(minMs, 60 + 4 * jitterMs + extraMs)) }

    /// ts بر حسبِ ۱/۱۶۰۰۰ ثانیه؛ arrival بر حسبِ ثانیه
    mutating func push(seq: UInt16, ts: UInt32, pcm: [Int16], arrival: TimeInterval) {
        // unwrap
        let ext: Int64
        if let h = highest, let l = lastSeq16 {
            let d = Int64(Int16(bitPattern: seq &- l))
            ext = h + d
            if d > 0 { highest = ext; lastSeq16 = seq }
        } else {
            ext = Int64(seq)
            highest = ext
            lastSeq16 = seq
        }
        let tsE: Int64
        if let lt = lastTs {
            let d = Int64(Int32(bitPattern: ts &- lt))
            tsE = tsLastExt + d
            if d > 0 { lastTs = ts; tsLastExt = tsE }
        } else {
            tsE = 0
            lastTs = ts
            tsLastExt = 0
        }
        // jitter
        let transit = arrival - Double(tsE) / 16000.0
        if let p = prevTransit {
            let d = abs(transit - p) * 1000
            jitterMs += (d - jitterMs) / 16
        }
        prevTransit = transit
        received += 1

        if let n = next, ext < n {
            if playing {
                dropped += 1                   // دیر رسیده
                return
            }
            next = ext                         // پیش‌بافر: فریمِ زودتر به‌جای دورریختن
        }
        if next == nil { next = ext }
        frames[ext] = pcm
        // انباشتگی: به هدف برگرد
        let cap = Int(max(targetMs * 2, 400) / JitterBuffer.frameMs)
        while frames.count > cap, let n = next {
            if frames.removeValue(forKey: n) != nil { dropped += 1 }
            next = n + 1
        }
    }

    /// هر ۲۰ms یک‌بار
    mutating func pop() -> JitterResult {
        guard let n = next else { return .wait }
        if !playing {
            if Double(frames.count) * JitterBuffer.frameMs < targetMs { return .wait }
            playing = true
        }
        if let f = frames.removeValue(forKey: n) {
            next = n + 1
            return .frame(f)
        }
        if frames.isEmpty {
            // بافر خالی: پیش‌بافرِ دوباره با هدفِ ۴۰ms بزرگ‌تر
            underruns += 1
            extraMs += 40
            playing = false
            return .wait
        }
        next = n + 1
        concealed += 1
        return .lost
    }

    mutating func reset() {
        self = JitterBuffer(minMs: minMs, maxMs: maxMs)
    }
}

/// PLC ساده: تکرارِ آخرین فریم با fade-out ۲۰ms؛ گم‌شدنِ پیاپی = سکوت
struct LossConcealer {
    private var last = [Int16]()
    private var consecutive = 0

    mutating func good(_ f: [Int16]) { last = f; consecutive = 0 }

    mutating func lost(samples: Int = 320) -> [Int16] {
        defer { consecutive += 1 }
        if consecutive > 0 || last.isEmpty { return [Int16](repeating: 0, count: samples) }
        var o = [Int16](repeating: 0, count: samples)
        for i in 0..<min(samples, last.count) {
            let g = 1.0 - Double(i) / Double(samples)
            o[i] = Int16(Double(last[i]) * g)
        }
        return o
    }
}
