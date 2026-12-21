import Foundation
import AVFoundation
import CoreLocation

/// صدای تماس: میکروفون → فریم‌های ۲۰ms (۱۶kHz mono PCM16) و پخشِ فریم‌های دریافتی با jitter buffer.
/// نشستِ AVAudioSession را CallKit فعال می‌کند؛ این کلاس فقط موتور را روشن/خاموش می‌کند.
final class AudioIO {
    static let sampleRate = 16000.0
    static let frameSamples = 320

    var onFrame: ((AudioFrame) -> Void)?
    private(set) var running = false

    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private var converter: AVAudioConverter?
    private let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    private let playFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private var pending = [Int16]()
    private var jitter = JitterBuffer()
    private var plc = LossConcealer()
    private var timer: DispatchSourceTimer?
    private var callId: UInt16 = 0
    private var seq: UInt16 = 0
    private var ts: UInt32 = 0
    private var codec: AudioCodec = PCM16Codec()
    private var decoders = [UInt8: AudioCodec]()
    private(set) var rxAccepted = 0, rxDropped = 0, txFrames = 0, playTicks = 0, rxPeak = 0, txPeak = 0, startErr = "", inRate = 0.0
    private var startedAt = Date()
    /// وضعیتِ فشردهٔ صدا برای عیب‌یابی (بدون محتوا/شماره)
    var diagLine: String {
        let r = AVAudioSession.sharedInstance().currentRoute
        let out = r.outputs.map { $0.portType.rawValue }.joined(separator: ",")
        let inp = r.inputs.map { $0.portType.rawValue }.joined(separator: ",")
        return "audio running=\(running) rx=\(rxAccepted) drop=\(rxDropped) tx=\(txFrames) ticks=\(playTicks) restarts=\(restarts) engine=\(engine.isRunning) rxPeak=\(rxPeak) txPeak=\(txPeak) inRate=\(Int(inRate)) out=[\(out)] in=[\(inp)] vol=\(AVAudioSession.sharedInstance().outputVolume) err=\(startErr) \(statsLine)"
    }

    /// بلندگوی بیرونی: پیش‌فرض گوشی (مثلِ تماسِ عادی)؛ کلیدِ «بلندگو» در صفحهٔ تماس
    static var useSpeaker = false
    /// بی‌صدا: فریمِ سکوت فرستاده می‌شود (جریان قطع نمی‌شود)
    static var muted = false

    static func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP])
        try? s.setPreferredSampleRate(16000)
        try? s.setPreferredIOBufferDuration(0.02)
    }

    func start(callId: Int, codecId: UInt8) {
        stop()
        guard let c = AudioCodecFactory.codec(for: codecId) else { return }   // TODO: Opus
        codec = c
        decoders = [codecId: c]
        self.callId = UInt16(truncatingIfNeeded: callId)
        seq = 0; ts = 0; pending.removeAll(); jitter = JitterBuffer()
        rxAccepted = 0; rxDropped = 0; txFrames = 0; playTicks = 0; rxPeak = 0; txPeak = 0; startErr = ""; inRate = 0; startedAt = Date()
        try? AVAudioSession.sharedInstance().setActive(true)
        if AudioIO.useSpeaker { try? AVAudioSession.sharedInstance().overrideOutputAudioPort(.speaker) }

        guard buildEngine() else { return }
        running = true
        cfgObs = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] n in
            guard let self, self.running, (n.object as AnyObject?) === self.engine else { return }
            self.restarts += 1; _ = self.buildEngine()   // تغییرِ مسیر (بلندگو/گوشی/بلوتوث، پایانِ بوق) موتور را متوقف می‌کند → دوباره بساز
        }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20))
        t.setEventHandler { [weak self] in self?.playTick() }
        t.resume()
        timer = t
    }

    private var cfgObs: NSObjectProtocol?
    private(set) var restarts = 0

    /// ساختِ گرافِ صدا (میکروفون → تبدیل؛ پخش‌کننده → خروجی). بعد از هر تغییرِ پیکربندی دوباره صدا زده می‌شود.
    @discardableResult private func buildEngine() -> Bool {
        engine.inputNode.removeTap(onBus: 0)
        player.stop(); engine.stop()
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        let input = engine.inputNode
        let inFmt = input.outputFormat(forBus: 0)
        inRate = inFmt.sampleRate
        if inFmt.sampleRate > 0 && inFmt.channelCount > 0 {
            converter = AVAudioConverter(from: inFmt, to: pcmFormat)
            input.installTap(onBus: 0, bufferSize: 320, format: inFmt) { [weak self] buf, _ in
                self?.captured(buf)
            }
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)
        if AudioIO.useSpeaker { try? AVAudioSession.sharedInstance().overrideOutputAudioPort(.speaker) }
        do {
            engine.prepare()
            try engine.start()
            player.play()
            return true
        } catch {
            startErr = "\(error)"
            return false
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        if let o = cfgObs { NotificationCenter.default.removeObserver(o); cfgObs = nil }
        if running {
            engine.inputNode.removeTap(onBus: 0)
            player.stop()
            engine.stop()
        }
        running = false
        pending.removeAll()
        jitter.reset()
        plc = LossConcealer()
    }

    // MARK: ضبط
    private func captured(_ buf: AVAudioPCMBuffer) {
        guard let conv = converter else { return }
        let ratio = AudioIO.sampleRate / buf.format.sampleRate
        let cap = AVAudioFrameCount(Double(buf.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: cap) else { return }
        var given = false
        var err: NSError?
        conv.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buf
        }
        guard err == nil, let ch = out.int16ChannelData else { return }
        let n = Int(out.frameLength)
        let samples = Array(UnsafeBufferPointer(start: ch[0], count: n))
        DispatchQueue.main.async { [weak self] in self?.enqueue(samples) }
    }

    private func enqueue(_ s: [Int16]) {
        guard running else { return }
        pending += s
        while pending.count >= AudioIO.frameSamples {
            let chunk = AudioIO.muted ? [Int16](repeating: 0, count: AudioIO.frameSamples) : Array(pending[0..<AudioIO.frameSamples])
            if let m = chunk.map({ abs(Int($0)) }).max(), m > txPeak { txPeak = m }
            pending.removeFirst(AudioIO.frameSamples)
            let payload = codec.encode(chunk)
            let f = AudioFrame(callId: callId, seq: seq, ts: ts, codec: codec.codecId, payload: payload)
            if payload.isEmpty { seq &+= 1; ts &+= UInt32(AudioIO.frameSamples); continue }
            seq &+= 1
            txFrames += 1
            ts &+= UInt32(AudioIO.frameSamples)
            onFrame?(f)
        }
    }

    // MARK: پخش
    func receive(_ f: AudioFrame) {
        guard running, f.callId == callId else { rxDropped += 1; return }
        rxAccepted += 1
        if decoders[f.codec] == nil { decoders[f.codec] = AudioCodecFactory.codec(for: f.codec) }
        guard let c = decoders[f.codec] else { return }
        jitter.push(seq: f.seq, ts: f.ts, pcm: c.decode(f.payload), arrival: Date().timeIntervalSince1970)
    }

    var statsLine: String {
        "jitter \(Int(jitter.jitterMs))ms · هدف \(Int(jitter.targetMs))ms · دریافت \(jitter.received) · گم‌شده/PLC \(jitter.concealed) · دیررس \(jitter.dropped) · خالی‌شدن \(jitter.underruns)"
    }

    private func playTick() {
        guard running else { return }
        // نگهبان: اگر موتور بی‌صدا متوقف شده (قطعِ صدای سیستم/تغییرِ مسیر)، دوباره راه بینداز
        if !engine.isRunning, playTicks % 25 == 0 { restarts += 1; _ = buildEngine() }
        playTicks += 1
        let pcm: [Int16]
        switch jitter.pop() {
        case .wait: return
        case .frame(let f): plc.good(f); pcm = f; if let m = f.map({ abs(Int($0)) }).max(), m > rxPeak { rxPeak = m }
        case .lost: pcm = plc.lost()
        }
        guard !pcm.isEmpty,
              let b = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(pcm.count)),
              let ch = b.floatChannelData else { return }
        b.frameLength = AVAudioFrameCount(pcm.count)
        for i in 0..<pcm.count { ch[0][i] = Float(pcm[i]) / 32768.0 }
        player.scheduleBuffer(b, completionHandler: nil)
    }
}

/// نگه‌دارندهٔ اتصال در پس‌زمینه (بدون APNs، فصل ۱۰.۲ گزینهٔ ۲): صدای بی‌صدا + مکانِ کم‌دقت. (ج) bluetooth-central جدا و همیشه فعال است.
final class KeepAliveService: NSObject, CLLocationManagerDelegate {
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private(set) var audioRunning = false
    private var location: CLLocationManager?
    private(set) var locationRunning = false
    var onWake: (() -> Void)?

    /// نگه‌دارندهٔ صدا؛ هنگامِ تماس (نشستِ voiceChat) باید خاموش باشد
    func apply(audio: Bool, location loc: Bool, callActive: Bool) {
        if audio && !callActive { startAudio() } else { stopAudio() }
        if loc { startLocation() } else { stopLocation() }
    }

    private func startAudio() {
        guard !audioRunning else { return }
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        guard let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 1600) else { return }
        b.frameLength = 1600
        if let ch = b.floatChannelData { for i in 0..<1600 { ch[0][i] = 0 } }   // سکوت
        do {
            try engine.start()
            player.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            player.play()
            audioRunning = true
        } catch {
            audioRunning = false
        }
    }

    private func stopAudio() {
        guard audioRunning else { return }
        player.stop()
        engine.stop()
        audioRunning = false
    }

    private func startLocation() {
        guard !locationRunning else { return }
        let m = location ?? CLLocationManager()
        location = m
        m.delegate = self
        m.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        m.distanceFilter = 3000
        m.pausesLocationUpdatesAutomatically = false
        m.activityType = .other
        if m.authorizationStatus == .notDetermined { m.requestAlwaysAuthorization() }
        if m.authorizationStatus == .authorizedAlways { m.allowsBackgroundLocationUpdates = true }
        m.startUpdatingLocation()
        m.startMonitoringSignificantLocationChanges()   // بیدارکنندهٔ پس از kill
        locationRunning = true
    }

    private func stopLocation() {
        guard locationRunning, let m = location else { return }
        m.stopUpdatingLocation()
        m.stopMonitoringSignificantLocationChanges()
        locationRunning = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedAlways { manager.allowsBackgroundLocationUpdates = true }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { onWake?() }
}


/// بوقِ محلیِ «در حال زنگ» برای تماسِ خروجی تا لحظهٔ پاسخ (۴۲۵Hz، ۱ ثانیه روشن و ۴ ثانیه خاموش)
final class RingbackTone {
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private(set) var running = false

    func start() {
        guard !running else { return }
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let n = 16000 * 5
        guard let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)), let ch = b.floatChannelData else { return }
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { ch[0][i] = i < 16000 ? Float(sin(2.0 * Double.pi * 425.0 * Double(i) / 16000.0)) * 0.25 : 0 }
        engine = AVAudioEngine(); player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        do {
            if AudioIO.useSpeaker { try? AVAudioSession.sharedInstance().overrideOutputAudioPort(.speaker) }
            try engine.start()
            player.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            player.play()
            running = true
        } catch { running = false }
    }

    func stop() {
        guard running else { return }
        player.stop(); engine.stop(); running = false
    }
}
