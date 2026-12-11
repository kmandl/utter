import AVFoundation

/// Records the microphone as 16 kHz mono WAV (ideal for Whisper).
final class Recorder: NSObject {
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private(set) var peak: Float = 0
    /// Start time (monotonic clock), in case neither the recorder nor the file provides a duration.
    private var startedAt: TimeInterval = 0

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
            OwnFiles.remove(url)
            throw error
        }
        r.isMeteringEnabled = true
        guard r.record() else {
            r.stop()
            OwnFiles.remove(url)
            throw NSError(domain: "Utter", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: L10n.t(.errRecordStart)])
        }
        recorder = r
        fileURL = url
        peak = 0
        startedAt = ProcessInfo.processInfo.systemUptime
    }

    /// Current level 0…1 (for the waveform).
    func level() -> Float {
        guard let r = recorder, r.isRecording else { return 0 }
        r.updateMeters()
        let db = r.averagePower(forChannel: 0)          // approx. -160 … 0 dB
        let lin = max(0, min(1, (db + 50) / 45))
        peak = max(peak, lin)
        return lin
    }

    /// Ends the recording. If the recorder has already stopped on its own (e.g. Bluetooth headset disconnected,
    /// input device changed), `currentTime` is 0 – in that case the file length or the time elapsed since
    /// the start is used so that a genuine recording is not deleted as "too short".
    func stop() -> (url: URL, duration: TimeInterval, peak: Float)? {
        guard let r = recorder, let url = fileURL else { return nil }
        let live = r.isRecording ? r.currentTime : 0
        r.stop()
        recorder = nil
        fileURL = nil
        var duration = live
        if duration <= 0 {
            duration = Recorder.fileDuration(url)
                ?? max(0, ProcessInfo.processInfo.systemUptime - startedAt)
        }
        return (url, duration, peak)
    }

    /// Length of a recording according to the file (seconds), or nil if it is not readable.
    static func fileDuration(_ url: URL) -> TimeInterval? {
        guard let f = try? AVAudioFile(forReading: url) else { return nil }
        let rate = f.fileFormat.sampleRate
        guard rate > 0 else { return nil }
        return Double(f.length) / rate
    }

    /// Leftover own recordings (`utter-<UUID>.wav|.m4a`) in the temporary folder, e.g. after a
    /// crash. What happens to them is decided by the app (`rescueLeftoverRecordings`) – never delete blindly.
    static func leftoverFiles() -> [URL] {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        return names.filter { RecordingFiles.isRecording($0) }.map { dir.appendingPathComponent($0) }
    }

    /// File of the running recording (nil if none is running).
    var currentFileURL: URL? { recorder != nil ? fileURL : nil }

    /// Deliberately discarded recording (Esc, too short): delete – only via `OwnFiles`.
    /// Only during a running recording; after `stop()` (file in progress or saved) it does nothing.
    func cancel() {
        guard let r = recorder else { return }
        let url = fileURL
        r.stop()
        recorder = nil
        fileURL = nil
        if let url = url { OwnFiles.remove(url) }
    }
}
