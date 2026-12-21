import Foundation
import AVFoundation
import AudioToolbox

/// Opus (codec=1): ۱۶kHz mono، فریم ۲۰ms (۳۲۰ نمونه)، ۲۴kbps، با AVAudioConverter (بدون وابستگیِ خارجی).
/// هر بسته = یک فریمِ خامِ Opus. TODO: PLC واقعی (فعلاً گم‌شدگی را jitter buffer با سکوت می‌پوشاند).
final class OpusCodec: AudioCodec {
    var codecId: UInt8 { AudioFrame.codecOpus }
    static let frameSamples = 320

    private let pcmFmt: AVAudioFormat
    private let opusFmt: AVAudioFormat
    private let enc: AVAudioConverter
    private let dec: AVAudioConverter

    init?() {
        guard let pf = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true) else { return nil }
        var asbd = AudioStreamBasicDescription(mSampleRate: 16000, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
                                               mBytesPerPacket: 0, mFramesPerPacket: UInt32(OpusCodec.frameSamples),
                                               mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        guard let of = AVAudioFormat(streamDescription: &asbd),
              let e = AVAudioConverter(from: pf, to: of),
              let d = AVAudioConverter(from: of, to: pf) else { return nil }
        e.bitRate = 24000
        pcmFmt = pf; opusFmt = of; enc = e; dec = d
    }

    func encode(_ pcm: [Int16]) -> [UInt8] {
        guard pcm.count == OpusCodec.frameSamples,
              let inBuf = AVAudioPCMBuffer(pcmFormat: pcmFmt, frameCapacity: AVAudioFrameCount(pcm.count)),
              let ch = inBuf.int16ChannelData else { return [] }
        inBuf.frameLength = AVAudioFrameCount(pcm.count)
        for i in 0..<pcm.count { ch[0][i] = pcm[i] }
        let out = AVAudioCompressedBuffer(format: opusFmt, packetCapacity: 4, maximumPacketSize: 1500)
        var given = false
        var err: NSError?
        _ = enc.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return inBuf
        }
        guard err == nil, out.byteLength > 0 else { return [] }
        return [UInt8](Data(bytes: out.data, count: Int(out.byteLength)))
    }

    func decode(_ payload: [UInt8]) -> [Int16] {
        guard !payload.isEmpty, payload.count <= 1500 else { return [] }
        let inBuf = AVAudioCompressedBuffer(format: opusFmt, packetCapacity: 1, maximumPacketSize: payload.count)
        payload.withUnsafeBytes { inBuf.data.copyMemory(from: $0.baseAddress!, byteCount: payload.count) }
        inBuf.byteLength = UInt32(payload.count)
        inBuf.packetCount = 1
        inBuf.packetDescriptions?[0] = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0,
                                                                    mDataByteSize: UInt32(payload.count))
        guard let out = AVAudioPCMBuffer(pcmFormat: pcmFmt, frameCapacity: 1920) else { return [] }
        var given = false
        var err: NSError?
        _ = dec.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return inBuf
        }
        guard err == nil, let ch = out.int16ChannelData else { return [] }
        var pcm = Array(UnsafeBufferPointer(start: ch[0], count: Int(out.frameLength)))
        // دیکُدرِ اپل در بستهٔ اول pre-skip را (۴۰ نمونه) حذف می‌کند؛ برای حفظِ زمان‌بندی با سکوت پر می‌شود
        if pcm.count < OpusCodec.frameSamples { pcm = [Int16](repeating: 0, count: OpusCodec.frameSamples - pcm.count) + pcm }
        return pcm
    }
}
