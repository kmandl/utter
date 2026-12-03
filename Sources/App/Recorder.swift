import AVFoundation

/// Nimmt das Mikrofon als 16-kHz-Mono-WAV auf (ideal für Whisper).
final class Recorder: NSObject {
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private(set) var peak: Float = 0

    var isRecording: Bool { recorder?.isRecording ?? false }

    func start() throws {
        cancel()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("utter-\(UUID().uuidString).wav")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let r = try AVAudioRecorder(url: url, settings: settings)
        r.isMeteringEnabled = true
        guard r.record() else {
            throw NSError(domain: "Utter", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: L10n.t(.errRecordStart)])
        }
        recorder = r
        fileURL = url
        peak = 0
    }

    /// Aktueller Pegel 0…1 (für die Wellenform).
    func level() -> Float {
        guard let r = recorder, r.isRecording else { return 0 }
        r.updateMeters()
        let db = r.averagePower(forChannel: 0)          // ca. -160 … 0 dB
        let lin = max(0, min(1, (db + 50) / 45))
        peak = max(peak, lin)
        return lin
    }

    func stop() -> (url: URL, duration: TimeInterval, peak: Float)? {
        guard let r = recorder, let url = fileURL else { return nil }
        let duration = r.currentTime
        r.stop()
        recorder = nil
        fileURL = nil
        return (url, duration, peak)
    }

    func cancel() {
        if let r = recorder {
            r.stop()
            r.deleteRecording()
        }
        recorder = nil
        fileURL = nil
    }
}
