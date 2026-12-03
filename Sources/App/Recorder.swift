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
            .appendingPathComponent(RecordingFiles.fileName())
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let r: AVAudioRecorder
        do {
            r = try AVAudioRecorder(url: url, settings: settings)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        r.isMeteringEnabled = true
        guard r.record() else {
            r.stop()
            try? FileManager.default.removeItem(at: url)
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

    /// Löscht übrig gebliebene Aufnahmen (`utter-*.wav`) im temporären Ordner, z. B. nach einem Absturz.
    static func removeLeftoverFiles() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names where RecordingFiles.isRecording(name) {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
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
