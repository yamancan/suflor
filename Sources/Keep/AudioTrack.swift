import AVFoundation

/// One AAC file. Second 0 is the start of the session and every pause is filled with silence, so the sound at
/// `event.at - session.started` belongs to that event. Written in pieces of two seconds: a crash loses at most the last ones.
final class AudioTrack {
    static let rate = 24_000.0
    private static let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!

    private let url: URL, started: Date, failed: () -> Void
    private let queue = DispatchQueue(label: "record.sound", qos: .utility)
    private var writer: AVAssetWriter?, input: AVAssetWriterInput?, converter: AVAudioConverter?
    private var written: Int64 = 0, broken = false
    private let lock = NSLock()
    private var waiting = 0.0  // seconds of sound not written yet

    init(_ url: URL, started: Date, failed: @escaping () -> Void) {
        self.url = url
        self.started = started
        self.failed = failed
        queue.async { self.open() }
    }

    /// From an audio thread, which only pays for a copy. `at`: when its first sample was heard.
    func add(_ buffer: AVAudioPCMBuffer, at: Date) {
        guard buffer.frameLength > 0, buffer.format.sampleRate > 0 else { return }
        let length = Double(buffer.frameLength) / buffer.format.sampleRate
        // A disk that cannot keep up costs sound, not memory. What is left out becomes silence.
        let hasRoom = lock.withLock {
            if waiting > 10 { return false }
            waiting += length
            return true
        }
        guard hasRoom else { return }
        let copy = buffer.copy() as? AVAudioPCMBuffer
        queue.async {
            if let copy { self.write(copy, at: at.timeIntervalSince(self.started)) }
            self.lock.withLock { self.waiting -= length }
        }
    }

    /// Both files get the length of the session.
    func close(at end: Date, _ done: @escaping () -> Void) {
        queue.async {
            self.fill(until: max(0.1, end.timeIntervalSince(self.started)))
            guard !self.broken, let writer = self.writer else {
                done()
                return
            }
            self.input?.markAsFinished()
            writer.finishWriting {
                if writer.status == .failed { self.fail(writer.error) }
                done()
            }
        }
    }

    private func open() {
        do {
            let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
            writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.rate, AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: 48_000,  // about 22 MB an hour
                ])
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            writer.startSession(atSourceTime: .zero)
            self.writer = writer
            self.input = input
        } catch { fail(error) }
    }

    private func fail(_ error: Error?) {
        if broken { return }
        broken = true
        log("record \(url.lastPathComponent): \(error?.localizedDescription ?? "?")")
        failed()
    }

    /// The two clocks drift apart, taps restart and buffers get lost: time decides where sound goes, not the count of samples.
    private func write(_ buffer: AVAudioPCMBuffer, at second: Double) {
        guard second >= 0, Double(written) / Self.rate - second < 0.1 else { return }
        if second - Double(written) / Self.rate > 0.1 { fill(until: second) }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: Self.format)
            if buffer.format.channelCount > 2 { converter?.channelMap = [0] }
        }
        let room = AVAudioFrameCount(Double(buffer.frameLength) * Self.rate / buffer.format.sampleRate) + 64
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: room) else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : buffer
        }
        append(out)
    }

    private func fill(until second: Double) {
        while !broken {
            let left = Int64(second * Self.rate) - written
            guard left > 0, let silence = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: 24_000) else { return }
            silence.frameLength = AVAudioFrameCount(min(left, 24_000))
            silence.floatChannelData![0].update(repeating: 0, count: Int(silence.frameLength))
            append(silence)
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard !broken, buffer.frameLength > 0, let writer, let input else { return }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(Self.rate)),
            presentationTimeStamp: CMTime(value: written, timescale: CMTimeScale(Self.rate)), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreate(
            allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
            formatDescription: buffer.format.formatDescription, sampleCount: CMItemCount(buffer.frameLength),
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
        guard let sample,
            CMSampleBufferSetDataBufferFromAudioBufferList(
                sample, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: buffer.audioBufferList)
                == noErr
        else { return }
        while writer.status == .writing, !input.isReadyForMoreMediaData { usleep(5000) }
        guard writer.status == .writing, input.append(sample) else {
            fail(writer.error)
            return
        }
        written += Int64(buffer.frameLength)
    }
}
