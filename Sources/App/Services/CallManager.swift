import Foundation
import CallKit
import AVFoundation

struct CallLogEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var number: String
    var name: String?
    var incoming: Bool
    var missed: Bool
    var ts: Date
}

final class CallManager: NSObject, ObservableObject, CXProviderDelegate {
    struct Active {
        var uuid: UUID
        var hostId: Int?
        var number: String
        var name: String?
        var incoming: Bool
        var answered: Bool
        var ref: String? = nil
        /// dialing | ringing | active | held
        var state: String = "dialing"
        var connectedAt: Date? = nil
        var endReason: String? = nil
    }
    @Published var muted = false
    @Published var speaker = false
    @Published var held = false
    /// تماسی که صفحهٔ تماسِ داخلِ اپ نشان می‌دهد (خروجی یا ورودیِ پاسخ‌داده‌شده)
    var current: Active? { calls.values.first(where: { !$0.incoming || $0.answered }) }
    /// پیامِ کوتاهِ پایانِ تماس («مشغول است»، «ناموفق») برای چند ثانیه روی صفحهٔ تماس
    @Published var lastEnd: (number: String, name: String?, text: String)? = nil

    @Published private(set) var calls: [UUID: Active] = [:]
    @Published private(set) var log: [CallLogEntry] = []
    /// تماس‌های خروجی‌ای که پیش از رسیدنِ شناسهٔ میزبان قطع شدند (با ref؛ اگر شناسه بعداً رسید، همان تماس قطع می‌شود)
    private var cancelledRefs: [String: Date] = [:]
    private let ringback = RingbackTone()

    /// ارسال پیام به میزبان
    var send: ((PolMessage) -> Void)?
    var nameLookup: ((String) -> String?)?
    var onAudioSessionActive: ((Bool) -> Void)?

    private let provider: CXProvider
    private let controller = CXCallController()
    private let logURL: URL

    override init() {
        let cfg = CXProviderConfiguration()
        cfg.supportsVideo = false
        cfg.maximumCallsPerCallGroup = 1
        cfg.maximumCallGroups = 2
        cfg.supportedHandleTypes = [.phoneNumber]
        cfg.includesCallsInRecents = true
        provider = CXProvider(configuration: cfg)
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        logURL = dir.appendingPathComponent("calllog.json")
        super.init()
        provider.setDelegate(self, queue: .main)
        if let d = try? Data(contentsOf: logURL), let l = try? JSONDecoder().decode([CallLogEntry].self, from: d) { log = l }
    }

    private func uuid(forHost id: Int) -> UUID? { calls.first(where: { $0.value.hostId == id })?.key }

    func deleteLog(_ ids: Set<UUID>) {
        log.removeAll { ids.contains($0.id) }
        if let d = try? JSONEncoder().encode(log) { try? d.write(to: logURL, options: .atomic) }
    }
    func clearLog() { deleteLog(Set(log.map { $0.id })) }

    private func appendLog(_ c: Active) {
        let e = CallLogEntry(number: c.number, name: c.name, incoming: c.incoming,
                             missed: c.incoming && !c.answered, ts: Date())
        log.insert(e, at: 0)
        if log.count > 200 { log.removeLast(log.count - 200) }
        if let d = try? JSONEncoder().encode(log) { try? d.write(to: logURL, options: .atomic) }
    }

    private func finish(_ u: UUID, reason: CXCallEndedReason?) {
        guard let c = calls[u] else { return }
        calls.removeValue(forKey: u)
        if calls.isEmpty { muted = false; AudioIO.muted = false; held = false; speaker = false; AudioIO.useSpeaker = false }
        ringback.stop()
        appendLog(c)
        if let r = reason { provider.reportCall(with: u, endedAt: Date(), reason: r) }
    }

    // MARK: از میزبان
    func hostCallIn(_ m: CallInMsg) {
        if uuid(forHost: m.id) != nil { return }
        let u = UUID()
        let display = m.name ?? nameLookup?(m.number)
        calls[u] = Active(uuid: u, hostId: m.id, number: m.number, name: display, incoming: true, answered: false)
        let upd = CXCallUpdate()
        upd.remoteHandle = CXHandle(type: .phoneNumber, value: m.number)
        upd.localizedCallerName = display ?? m.number
        upd.hasVideo = false
        upd.supportsHolding = true
        upd.supportsDTMF = true
        upd.supportsGrouping = false
        upd.supportsUngrouping = false
        provider.reportNewIncomingCall(with: u, update: upd) { [weak self] err in
            if err != nil {
                // مثلاً «مزاحم نشوید»: به میزبان خبر بده که رد شد
                self?.send?(.callReject(CallIdMsg(id: m.id)))
                self?.calls.removeValue(forKey: u)
            }
        }
    }

    func hostCallState(_ m: CallStateMsg) {
        var u = uuid(forHost: m.id)
        if u == nil, let r = m.ref {
            // پاسخِ call.dial: فقط با ref ِ خودِ ما وصل می‌شود (تماسِ کلاینت‌های دیگر هرگز به تماسِ ما نمی‌چسبد)
            if let p = calls.first(where: { $0.value.ref == r && $0.value.hostId == nil }) {
                calls[p.key]?.hostId = m.id
                u = p.key
            } else if cancelledRefs[r] != nil, m.s != "ended" {
                cancelledRefs.removeValue(forKey: r)
                send?(.callEnd(CallIdMsg(id: m.id, ref: r)))
                return
            }
        }
        guard let uu = u else { return }
        switch m.s {
        case "dialing":
            calls[uu]?.state = "dialing"
            provider.reportOutgoingCall(with: uu, startedConnectingAt: Date())
        case "active":
            ringback.stop()
            calls[uu]?.answered = true
            if calls[uu]?.connectedAt == nil { calls[uu]?.connectedAt = Date() }
            calls[uu]?.state = "active"; held = false
            if calls[uu]?.incoming == false { provider.reportOutgoingCall(with: uu, connectedAt: Date()) }
        case "held":
            calls[uu]?.state = "held"; held = true
        case "ended":
            if let c = calls[uu] {
                let t = endText(m.reason, wasActive: c.connectedAt != nil)
                if let t { lastEnd = (c.number, c.name, t); DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.lastEnd = nil } }
            }
            finish(uu, reason: remoteEndReason(m.reason))
        default:
            break
        }
    }

    private func endText(_ r: String?, wasActive: Bool) -> String? {
        switch r {
        case "busy": return "User Busy"
        case "failed": return "Call Failed"
        case "declined": return "Call Declined"
        case "missed", "unanswered": return wasActive ? "Call Ended" : "No Answer"
        default: return "Call Ended"
        }
    }

    // MARK: کنترل‌های صفحهٔ تماس
    func endCurrent() { if let u = current?.uuid { controller.request(CXTransaction(action: CXEndCallAction(call: u))) { _ in } } }
    func toggleMute() { if let u = current?.uuid { controller.request(CXTransaction(action: CXSetMutedCallAction(call: u, muted: !muted))) { _ in } } }
    func toggleHold() { if let u = current?.uuid { controller.request(CXTransaction(action: CXSetHeldCallAction(call: u, onHold: !held))) { _ in } } }
    func toggleSpeaker() {
        speaker.toggle(); AudioIO.useSpeaker = speaker
        try? AVAudioSession.sharedInstance().overrideOutputAudioPort(speaker ? .speaker : .none)
    }
    func dtmf(_ d: String) { if let u = current?.uuid { controller.request(CXTransaction(action: CXPlayDTMFCallAction(call: u, digits: d, type: .singleTone))) { _ in } } }

    private func remoteEndReason(_ r: String?) -> CXCallEndedReason {
        switch r {
        case "failed", "busy": return .failed
        case "unanswered", "missed": return .unanswered
        case "declined": return .declinedElsewhere
        case "answered_elsewhere": return .answeredElsewhere
        default: return .remoteEnded
        }
    }

    /// صدای واقعیِ شبکه (بوقِ آزاد/پیامِ اپراتور) رسید → بوقِ محلی خاموش
    func remoteAudioStarted() { ringback.stop() }

    func hostLost() {
        for u in Array(calls.keys) { finish(u, reason: .failed) }
    }

    // MARK: از رابط
    /// خطِ تماس: انتخابِ این تماس، وگرنه پیش‌فرضِ کاربر (از AppModel)
    var defaultSim: (() -> Int?)?
    private var simFor: [UUID: Int] = [:]

    func startCall(number: String, sim: Int? = nil) {
        let n = number.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        let u = UUID()
        if let sim { simFor[u] = sim }
        let action = CXStartCallAction(call: u, handle: CXHandle(type: .phoneNumber, value: n))
        controller.request(CXTransaction(action: action)) { _ in }
    }

    func endAll() {
        for u in calls.keys { controller.request(CXTransaction(action: CXEndCallAction(call: u))) { _ in } }
    }

    func sendDTMF(_ digit: String, callUUID: UUID) {
        if let id = calls[callUUID]?.hostId { send?(.callDtmf(CallDtmfMsg(id: id, d: digit))) }
    }

    // MARK: CXProviderDelegate
    func providerDidReset(_ provider: CXProvider) {
        for u in Array(calls.keys) {
            if let id = calls[u]?.hostId { send?(.callEnd(CallIdMsg(id: id))) }
        }
        calls.removeAll()
        onAudioSessionActive?(false)
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        let num = action.handle.value
        let ref = action.callUUID.uuidString
        calls[action.callUUID] = Active(uuid: action.callUUID, hostId: nil, number: num,
                                        name: nameLookup?(num), incoming: false, answered: false, ref: ref)
        AudioIO.configureSession()
        send?(.callDial(CallDialMsg(number: num, sim: simFor.removeValue(forKey: action.callUUID) ?? defaultSim?(), ref: ref)))
        let upd = CXCallUpdate()
        upd.remoteHandle = action.handle
        upd.localizedCallerName = nameLookup?(num) ?? num
        upd.supportsDTMF = true
        upd.supportsHolding = true
        provider.reportCall(with: action.callUUID, updated: upd)
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: Date())   // «در حال برقراری…» همین حالا نشان داده شود
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        AudioIO.configureSession()
        if let id = calls[action.callUUID]?.hostId {
            calls[action.callUUID]?.answered = true
            send?(.callAccept(CallIdMsg(id: id)))
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        if let c = calls[action.callUUID] {
            if let id = c.hostId {
                if c.incoming && !c.answered { send?(.callReject(CallIdMsg(id: id))) }
                else { send?(.callEnd(CallIdMsg(id: id))) }
            } else if !c.incoming, let r = c.ref {
                // شناسهٔ میزبان هنوز نرسیده: با ref همین حالا قطع کن (میزبان اگر تماس هنوز ساخته نشده، آن را لغو می‌کند)
                cancelledRefs[r] = Date()
                cancelledRefs = cancelledRefs.filter { Date().timeIntervalSince($0.value) < 60 }
                send?(.callEnd(CallIdMsg(id: -1, ref: r)))
            }
            calls.removeValue(forKey: action.callUUID)
            if calls.isEmpty { muted = false; AudioIO.muted = false; held = false; speaker = false; AudioIO.useSpeaker = false }
            ringback.stop()
            appendLog(c)
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
        if let id = calls[action.callUUID]?.hostId {
            send?(action.isOnHold ? .callHold(CallIdMsg(id: id)) : .callUnhold(CallIdMsg(id: id)))
            held = action.isOnHold
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXPlayDTMFCallAction) {
        sendDTMF(action.digits, callUUID: action.callUUID)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        muted = action.isMuted; AudioIO.muted = action.isMuted
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        if calls.values.contains(where: { !$0.incoming && !$0.answered }) { ringback.start() }
        onAudioSessionActive?(true)
    }
    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) { ringback.stop(); onAudioSessionActive?(false) }
}
