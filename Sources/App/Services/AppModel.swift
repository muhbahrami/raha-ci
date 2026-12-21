import Foundation
import SwiftUI
import UIKit
import Intents

final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var paired: PairedHost?
    @Published var activeKind: LinkKind?
    @Published var hostName: String = ""
    @Published var hostState: StateMsg?
    @Published var hotspot: HotspotInfoMsg?
    @Published var ussdPending: String?
    @Published var ussdAlert: String?
    @Published var ussdMore = false
    @Published var ussdCode = ""
    @Published var ussdHistory: [String] = []
    /// فقط متنِ پاسخ (بدونِ کد) برای پنجرهٔ USSD
    @Published var ussdText = ""
    private var ussdTimer: DispatchWorkItem?
    @Published var statusText: String = "قطع"
    @Published var lastError: String?
    @Published var showPairing = false
    @Published var rttMs: Int?
    @Published var diagLog: [String] = []
    @Published var linkRows: [String] = []

    let links = LinkManager()
    let calls = CallManager()
    let sms = SmsStore()
    let contacts = ContactsStore()
    let notifier = NotificationManager()
    let audio = AudioIO()
    let keepAlive = KeepAliveService()
    let ble = BLECentral()

    private var pendingToken: [UInt8]?
    private var pendingInfo: PairingInfo?
    private var timer: Timer?
    private var sessionActive = false
    private var pendingAudio: AudioStartMsg?
    private var currentAudioCall: Int?

    init() {
        paired = PairStore.loadHost()
        wire()
        notifier.setup()
        calls.nameLookup = { [weak self] n in self?.contacts.name(for: n) }
        calls.defaultSim = { [weak self] in guard let self else { return nil }; return self.line(nil, self.voiceSlot) }
    }

    // MARK: سیم‌کشی
    private func wire() {
        links.onControl = { [weak self] m, kind in self?.handle(m, from: kind) }
        links.onAudio = { [weak self] f in self?.audio.receive(f) }
        links.onActiveChanged = { [weak self] k in
            self?.activeKind = k
            self?.log("مسیر فعال: \(k?.title ?? "هیچ")")
            self?.statusText = k.map { "وصل: \($0.title)" } ?? "قطع"
            if k == nil { self?.calls.hostLost() }
        }
        links.onEstablished = { [weak self] conn in self?.established(conn) }
        calls.send = { [weak self] m in self?.links.send(m) }
        calls.onAudioSessionActive = { [weak self] on in self?.audioSession(on) }
        audio.onFrame = { [weak self] f in self?.links.sendAudio(f) }
        notifier.onReply = { [weak self] addr, text in self?.sendSms(to: addr, body: text) }
    }

    func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.heartbeat() }
    }

    /// هر ۲ ثانیه: ping به همهٔ مسیرها (تماس فعال یا نه) و به‌روزرسانیِ RTT/تشخیص
    private func heartbeat() {
        links.tick()
        rttMs = links.active?.rtt.map { Int($0 * 1000) }
        linkRows = links.connections.map { c in
            let r = c.rtt.map { "\(Int($0 * 1000))ms" } ?? "—"
            return "\(c.kind.title): \(c.phase) · RTT \(r)\(links.isHealthy(c) ? " · سالم" : "")"
        }
        if currentAudioCall != nil { log("صدا: " + audio.statsLine + " · مسیر \(activeKind?.title ?? "—") · RTT \(rttMs ?? -1)ms") }
    }

    func log(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        diagLog.append("\(f.string(from: Date())) \(s)")
        if diagLog.count > 300 { diagLog.removeFirst(diagLog.count - 300) }
    }

    // MARK: اتصال
    func connectIfPaired() {
        guard let p = paired else { return }
        startTimer()
        buildLinks(host: p, token: nil)
        applyKeepAlive()
    }

    private func credentials(_ host: [UInt8], token: [UInt8]?) -> ClientCredentials {
        ClientCredentials(staticKey: PairStore.clientKey(), hostStaticPub: host, token: token)
    }

    private func buildLinks(host: PairedHost, token: [UInt8]?) {
        links.stopAll()
        let creds = credentials(host.hostStaticPub, token: token)
        var ips = [String]()
        if !Prefs.manualHostIP.isEmpty { ips.append(Prefs.manualHostIP) }
        if let l = host.lastIP, !ips.contains(l) { ips.append(l) }
        for g in ["192.168.43.1", "172.20.10.1"] where !ips.contains(g) { ips.append(g) }
        for ip in ips { links.add(PolConnection(link: TCPLink(host: ip, port: host.port), credentials: creds)) }
        links.add(PolConnection(link: ble.l2cap, credentials: creds))
        links.add(PolConnection(link: ble.gatt, credentials: creds))
        if let url = URL(string: Prefs.relayURL), !Prefs.relayURL.isEmpty {
            let room: [UInt8]
            let key: [UInt8]
            if let ps = host.pairSecret, token == nil {
                room = PolCrypto.relayId(pairSecret: ps); key = PolCrypto.relayKey(pairSecret: ps)
            } else if let t = token {
                room = PolCrypto.pairRelayId(token: t); key = PolCrypto.pairRelayKey(token: t)
            } else {
                room = []; key = []
            }
            if !room.isEmpty { links.add(PolConnection(link: RelayLink(url: url, room: room, relayKey: key), credentials: creds)) }
        }
        for c in links.connections { c.start() }
    }

    // MARK: جفت‌شدن
    func pair(with info: PairingInfo) {
        guard let pub = info.hostStaticPub, let tok = info.token else { lastError = "QR نامعتبر"; return }
        let host = PairedHost(hostId: info.id, name: info.n ?? "گوشی", hostStaticPub: pub, port: info.port,
                              pairSecret: nil, lastIP: nil)
        pendingToken = tok
        pendingInfo = info
        paired = host
        PairStore.saveHost(host)
        startTimer()
        statusText = "در حال جفت‌شدن…"
        buildLinks(host: host, token: tok)
    }

    func unpair() {
        links.stopAll()
        PairStore.forget()
        paired = nil
        hostName = ""
        hostState = nil
        statusText = "قطع"
    }

    private func established(_ conn: PolConnection) {
        log("handshake موفق روی \(conn.kind.title)")
        if pendingToken != nil, var host = paired, let h = conn.handshakeHash {
            host.pairSecret = PolCrypto.pairSecret(handshakeHash: h)
            paired = host
            PairStore.saveHost(host)
            pendingToken = nil
            pendingInfo = nil
            // با prologue ِ عادی و اتاقِ رلهٔ نهایی دوباره وصل شو
            DispatchQueue.main.async { [weak self] in self?.connectIfPaired() }
            return
        }
        if let t = conn.link as? TCPLink, var host = paired, host.lastIP != t.host {
            host.lastIP = t.host
            paired = host
            PairStore.saveHost(host)
        }
        links.send(.smsSync(SmsSyncMsg(since: Prefs.lastSmsSync)))
        refreshBlocked()
        refreshDevice()
        links.send(.contactsSync(ContactsSyncMsg(since: nil)))
    }

    // MARK: پیام‌های میزبان
    private func handle(_ m: PolMessage, from kind: LinkKind) {
        switch m {
        case .hello(let h): hostName = h.name ?? hostName
        case .state(let s): hostState = s
        case .callIn(let c): calls.hostCallIn(c)
        case .callState(let s): calls.hostCallState(s)
        case .audioStart(let a):
            if a.mode == "direct" { calls.remoteAudioStarted() }
            startAudio(a)
        case .audioStop: stopAudio()
        case .smsIn(let s): receiveSms(s, notify: true)
        case .smsBatch(let b):
            for s in b.items { receiveSms(s, notify: false) }
        case .smsSent(let r):
            sms.setStatus(id: r.rid, status: r.ok ? "sent" : "failed")
            if !r.ok { lastError = r.err }
        case .contactsBatch(let b): contacts.merge(b.items)
        case .block(let b): if b.op == "list", let l = b.items { sms.replaceBlocked(l) }
        case .dev(let d):
            if d.op == "state" { device = d; devBusy = false; if let e = d.err { devError = e } }
        case .hotspotInfo(let h): hotspot = h
        case .ussdResult(let r):
            ussdPending = nil
            let code = r.code ?? "USSD"
            let txt = r.text ?? ""
            let line = "\(code): \(txt)"
            ussdHistory.insert(line, at: 0)
            ussdTimer?.cancel()
            ussdText = txt.trimmingCharacters(in: .whitespacesAndNewlines)
            ussdAlert = line
            ussdMore = r.more ?? false
            ussdCode = code
        default: break
        }
    }

    private func receiveSms(_ s: SmsInMsg, notify: Bool) {
        let item = SmsItem(id: s.id.value, address: s.from, body: s.body, ts: s.ts, outgoing: false, otp: s.otp, status: "sent")
        let isNew = sms.add(item)
        if s.ts > Prefs.lastSmsSync { Prefs.lastSmsSync = s.ts }
        if isNew && notify && !sms.isMuted(s.from) { notifier.post(item, displayName: contacts.name(for: s.from)) }
    }

    private func ussdFail(_ t: String) { ussdPending = nil; ussdMore = false; ussdText = t; ussdAlert = t }
    private func armUssdTimeout() {
        ussdTimer?.cancel()
        let w = DispatchWorkItem { [weak self] in if self?.ussdPending != nil { self?.ussdFail("No response from the carrier. Try again.") } }
        ussdTimer = w; DispatchQueue.main.asyncAfter(deadline: .now() + 40, execute: w)
    }

    func sendUssd(_ code: String, sim: Int? = nil) {
        ussdAlert = nil; ussdMore = false; ussdPending = code
        if !links.send(.ussdSend(UssdSendMsg(code: code, sim: line(sim, voiceSlot) ?? 0, rid: UUID().uuidString))) {
            ussdFail("Not connected to \(paired?.name ?? "your Android phone").")
        } else { armUssdTimeout() }
    }

    func ussdReply(_ text: String) {
        ussdPending = ussdCode; ussdAlert = nil; ussdMore = false
        if !links.send(.ussdReply(UssdReplyMsg(code: ussdCode, text: text, rid: UUID().uuidString))) { ussdFail("Connection lost.") } else { armUssdTimeout() }
    }

    func ussdCancel() {
        ussdTimer?.cancel()
        ussdAlert = nil; ussdMore = false; ussdPending = nil
        _ = links.send(.ussdCancel(UssdCancelMsg()))
    }

    // MARK: Cellular (گوشیِ اندروید) و خطِ پیش‌فرض
    @Published var device: DevMsg?
    @Published var devBusy = false
    @Published var devError: String?
    @Published var voiceSlot: Int = UserDefaults.standard.object(forKey: "polVoiceSlot") as? Int ?? -1 { didSet { UserDefaults.standard.set(voiceSlot, forKey: "polVoiceSlot") } }
    @Published var smsSlot: Int = UserDefaults.standard.object(forKey: "polSmsSlot") as? Int ?? -1 { didSet { UserDefaults.standard.set(smsSlot, forKey: "polSmsSlot") } }
    var sims: [DevSim] { device?.sims ?? (hostState?.sims ?? []).map { DevSim(slot: $0.slot, subId: nil, label: $0.label, carrier: nil) } }
    func simName(_ slot: Int) -> String {
        guard let s = sims.first(where: { $0.slot == slot }) else { return slot == 0 ? "Primary" : "Secondary" }
        let n = (s.label?.isEmpty == false ? s.label! : s.carrier) ?? ""
        return n.isEmpty ? (slot == 0 ? "Primary" : "Secondary") : n
    }
    /// خطِ هر کار: انتخابِ صریح، وگرنه پیش‌فرضِ کاربر، وگرنه پیش‌فرضِ خودِ اندروید (nil)
    func line(_ explicit: Int?, _ pref: Int) -> Int? { explicit ?? (pref >= 0 && sims.contains { $0.slot == pref } ? pref : nil) }
    func refreshDevice() { _ = links.send(.dev(DevMsg(op: "get"))) }
    func setDevice(airplane: Bool? = nil, data: Bool? = nil, dataSlot: Int? = nil) {
        devError = nil
        guard links.send(.dev(DevMsg(op: "set", airplane: airplane, data: data, dataSlot: dataSlot))) else { devError = "Not connected to \(paired?.name ?? "your Android phone")."; return }
        devBusy = true
    }

    /// مسدود/آزاد: روی خودِ اندروید هم اعمال می‌شود تا تماس و پیامکِ آن شماره اصلاً نرسد
    func setBlocked(_ number: String, _ on: Bool) {
        sms.setBlocked(number, on)
        _ = links.send(.block(BlockMsg(op: on ? "add" : "remove", number: number, items: nil)))
    }
    func refreshBlocked() { _ = links.send(.block(BlockMsg(op: "list", number: nil, items: nil))) }

    func sendSms(to: String, body: String, sim: Int? = nil) {
        let rid = UUID().uuidString
        let item = SmsItem(id: rid, address: to, body: body, ts: Int64(Date().timeIntervalSince1970 * 1000),
                           outgoing: true, otp: nil, status: "pending")
        sms.add(item)
        if !links.send(.smsSend(SmsSendMsg(rid: rid, to: to, body: body, sim: line(sim, smsSlot)))) {
            sms.setStatus(id: rid, status: "failed")
        }
    }

    // MARK: صدا
    private func startAudio(_ a: AudioStartMsg) {
        log("audio.start id=\(a.id) codec=\(a.codec)")
        pendingAudio = a
        if sessionActive { beginAudio() }
    }

    private func beginAudio() {
        guard let a = pendingAudio else { return }
        applyKeepAlive()
        audio.start(callId: a.id, codecId: UInt8(truncatingIfNeeded: a.codec))
        currentAudioCall = a.id
    }

    /// خلاصهٔ فنیِ صدای تماس (بدون شماره/محتوا) برای عیب‌یابیِ میدانی
    private func uploadAudioDiag() {
        guard audio.running else { return }
        let line = "ios-audio " + audio.diagLine + " path=\(activeKind?.title ?? "-") p2p=\(links.p2pAlive)"
        log(line)
        let base = Prefs.relayURL.replacingOccurrences(of: "wss://", with: "https://").replacingOccurrences(of: "ws://", with: "http://")
        guard let u = URL(string: (base.hasSuffix("/r") ? String(base.dropLast(2)) : base) + "/crash") else { return }
        var r = URLRequest(url: u); r.httpMethod = "POST"; r.httpBody = line.data(using: .utf8); r.timeoutInterval = 10
        URLSession.shared.dataTask(with: r).resume()
    }

    private func stopAudio() {
        pendingAudio = nil
        uploadAudioDiag()
        audio.stop()
        currentAudioCall = nil
        applyKeepAlive()
    }

    private func audioSession(_ on: Bool) {
        sessionActive = on
        if on { beginAudio() } else { uploadAudioDiag(); audio.stop() }
    }

    func applyKeepAlive() {
        let on = paired != nil
        keepAlive.onWake = { [weak self] in self?.links.tick() }
        keepAlive.apply(audio: on && Prefs.keepAlive, location: on && Prefs.keepAliveLocation,
                        callActive: currentAudioCall != nil || pendingAudio != nil)
    }

    // MARK: Intent
    func handleStartCall(_ activity: NSUserActivity) {
        guard let intent = activity.interaction?.intent as? INStartCallIntent,
              let v = intent.contacts?.first?.personHandle?.value else { return }
        calls.startCall(number: v)
    }
}
