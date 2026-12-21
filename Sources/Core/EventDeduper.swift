import Foundation

/// میزبان رویدادهای کنترلی را روی همهٔ نشست‌ها می‌فرستد؛ کلاینت باید یک بار پردازش کند.
struct EventDeduper {
    var ttl: TimeInterval = 120
    private var seen = [String: TimeInterval]()
    private var lastCallState = [Int: String]()

    private mutating func once(_ key: String, _ now: TimeInterval) -> Bool {
        if seen.count > 512 { seen = seen.filter { now - $0.value < ttl } }
        if let t = seen[key], now - t < ttl { return false }
        seen[key] = now
        return true
    }

    /// true = تکراری است و باید نادیده گرفته شود
    mutating func isDuplicate(_ m: PolMessage, now: TimeInterval) -> Bool {
        switch m {
        case .callIn(let c):
            return !once("call.in:\(c.id)", now)
        case .callState(let s):
            let v = "\(s.s)|\(s.reason ?? "")"
            if lastCallState[s.id] == v { return true }
            lastCallState[s.id] = v
            if s.s == "ended" {
                // اجازهٔ تماسِ تازه با همان id
                seen["call.in:\(s.id)"] = nil
                seen["audio.start:\(s.id)"] = nil
                seen["audio.stop:\(s.id)"] = nil
            }
            return false
        case .audioStart(let a):
            seen["audio.stop:\(a.id)"] = nil
            return !once("audio.start:\(a.id)", now)
        case .audioStop(let a):
            seen["audio.start:\(a.id)"] = nil
            return !once("audio.stop:\(a.id)", now)
        case .smsIn(let s):
            return !once("sms.in:\(s.from)|\(s.ts)|\(s.body)", now)
        default:
            return false
        }
    }
}
