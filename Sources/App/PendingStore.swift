import AVFoundation
import Foundation

/// Recordings kept because of a transient failure (offline, Groq overloaded …) and therefore
/// not processed: `~/Library/Application Support/Utter/Pending` (readable only by you).
/// Naming scheme and expiry are defined in `PendingFiles` (Sources/Core).
final class PendingStore {
    private let fm = FileManager.default

    /// The only folder besides the temporary one where Utter deletes files (see `OwnFiles`).
    static var directoryURL: URL {
        Settings.shared.supportDir.appendingPathComponent("Pending", isDirectory: true)
    }

    var directory: URL { PendingStore.directoryURL }

    /// Create the folder (0700) or fix up its permissions if it already exists; exclude it from backups.
    private func ensureDirectory() throws {
        let dir = directory
        try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        // Fixing permissions is not critical: if it fails, keep the recordings anyway.
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        excludeFromBackup(dir)
    }

    /// At launch: exclude an already existing folder (older versions) from backups.
    func excludeExistingFromBackup() {
        let dir = directory
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return }
        excludeFromBackup(dir)
    }

    /// Time Machine should not back up kept recordings (otherwise they would stay in the backup for months
    /// after expiry or deletion). The flag on the folder also applies to files placed in it later.
    private func excludeFromBackup(_ dir: URL) {
        var url = dir
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do { try url.setResourceValues(values) } catch {
            let ns = error as NSError
            NSLog("Utter: could not exclude Pending from backup (%@ %ld)", ns.domain, ns.code)
        }
    }

    /// Keeps a temporary recording in the pending folder. The mode is encoded in the file name
    /// (`PendingFiles.mode(fromName:)`) so that it is later sent in the same mode.
    /// Procedure (crash-safe):
    /// 1. Move the WAV into the folder under its final name `pending-….wav` – from here on it is safe.
    /// 2. Create `pending-….converting.m4a` (AAC, mono, 16 kHz, ~32 kbit/s) from it and verify it; this name
    ///    never counts as a kept recording and is deleted at launch.
    /// 3. Rename to `pending-….m4a` (same folder, atomic), and only then delete the WAV.
    /// If 2 or 3 fails, the WAV stays (a recording is never lost).
    /// Deliberately runs synchronously on the main thread: short recordings are converted immediately, very long
    /// ones (up to 10 minutes) briefly block the app; in return nothing else can touch the files concurrently.
    /// `compress: false` (when quitting the app): only move, the WAV stays a WAV.
    /// - Returns: new location (.m4a or .wav), or nil if that was not possible (the file then stays where it was).
    @discardableResult
    func keep(_ url: URL, mode: DictationMode, compress: Bool = true, now: Date = Date()) -> URL? {
        let wav = directory.appendingPathComponent(PendingFiles.makeName(date: now, uuid: UUID(), mode: mode))
        do {
            try ensureDirectory()
            try fm.moveItem(at: url, to: wav)
        } catch {
            // An aborted copy (different volume) can leave a partial file behind – delete it only
            // while the original still exists.
            if fm.fileExists(atPath: url.path) { OwnFiles.remove(wav) }
            let ns = error as NSError
            NSLog("Utter: could not keep recording (%@ %ld)", ns.domain, ns.code)
            return nil
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: wav.path)
        guard compress else { return wav }
        return compressToAAC(wav) ?? wav
    }

    /// At launch, deletes leftovers of an aborted conversion: `*.converting.m4a` and a WAV whose
    /// verified `.m4a` already sits next to it (crash between rename and delete).
    func removeConversionLeftovers() {
        let dir = directory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        let present = Set(names)
        for name in names {
            if PendingFiles.isConvertingName(name) {
                OwnFiles.remove(dir.appendingPathComponent(name))
            } else if let m4a = PendingFiles.m4aName(forWav: name), present.contains(m4a) {
                // Delete only if the .m4a is really readable and complete (e.g. after a power failure
                // it could be empty). Otherwise discard the .m4a and keep the WAV.
                let wavURL = dir.appendingPathComponent(name)
                let m4aURL = dir.appendingPathComponent(m4a)
                if let wav = try? AVAudioFile(forReading: wavURL),
                   PendingStore.isPlausible(m4aURL, sourceFrames: wav.length) {
                    OwnFiles.remove(wavURL)
                } else {
                    OwnFiles.remove(m4aURL)
                }
            }
        }
    }

    // MARK: AAC

    /// Converts a kept WAV into `pending-….m4a` and then deletes the WAV.
    /// - Returns: the `.m4a`, or nil (the WAV then stays unchanged and no partial file remains).
    private func compressToAAC(_ wav: URL) -> URL? {
        let dir = wav.deletingLastPathComponent()
        guard let tmpName = PendingFiles.convertingName(forWav: wav.lastPathComponent),
              let finalName = PendingFiles.m4aName(forWav: wav.lastPathComponent) else { return nil }
        let tmp = dir.appendingPathComponent(tmpName)
        let m4a = dir.appendingPathComponent(finalName)
        guard PendingStore.encodeVerified(from: wav, to: tmp) else {
            OwnFiles.remove(tmp)
            NSLog("Utter: AAC conversion failed, keeping WAV")
            return nil
        }
        do {
            try fm.moveItem(at: tmp, to: m4a)
        } catch {
            OwnFiles.remove(tmp)
            OwnFiles.remove(m4a)
            let ns = error as NSError
            NSLog("Utter: could not rename AAC file, keeping WAV (%@ %ld)", ns.domain, ns.code)
            return nil
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: m4a.path)
        if !OwnFiles.remove(wav) {
            // Otherwise two copies would exist (and be sent twice) – better to keep the WAV.
            OwnFiles.remove(m4a)
            return nil
        }
        return m4a
    }

    private enum EncodeResult {
        case done(sourceFrames: AVAudioFramePosition)
        /// Source is not 16 kHz mono (or empty/unreadable): no further attempt.
        case unsupportedInput
        case failed
    }

    /// Create and verify the AAC: first at 32 kbit/s; if the encoder rejects that, at its default bitrate.
    private static func encodeVerified(from wav: URL, to out: URL) -> Bool {
        for bitRate in [32000, nil] as [Int?] {
            OwnFiles.remove(out)
            switch encodeAAC(from: wav, to: out, bitRate: bitRate) {
            case .done(let frames):
                if isPlausible(out, sourceFrames: frames) { return true }
            case .unsupportedInput:
                return false
            case .failed:
                break
            }
        }
        return false
    }

    /// Reads the WAV block by block and writes it as AAC.
    /// The output file is only completely written when the `AVAudioFile` is released (macOS 12 has
    /// no `close()`), hence everything runs in its own autorelease pool.
    private static func encodeAAC(from src: URL, to dst: URL, bitRate: Int?) -> EncodeResult {
        var result = EncodeResult.failed
        autoreleasepool { () -> Void in
            let input: AVAudioFile
            do { input = try AVAudioFile(forReading: src) } catch {
                result = .unsupportedInput
                return
            }
            let format = input.processingFormat
            // Recordings are 16 kHz mono; do not convert anything else (keep the WAV).
            guard input.length > 0, format.channelCount == 1, format.sampleRate == 16000 else {
                result = .unsupportedInput
                return
            }
            do {
                var settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 16000,
                    AVNumberOfChannelsKey: 1,
                ]
                if let b = bitRate { settings[AVEncoderBitRateKey] = b }
                let output = try AVAudioFile(forWriting: dst, settings: settings,
                                             commonFormat: format.commonFormat, interleaved: format.isInterleaved)
                let outFormat = output.processingFormat
                guard outFormat.sampleRate == format.sampleRate, outFormat.channelCount == format.channelCount,
                      outFormat.commonFormat == format.commonFormat,
                      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16384) else { return }
                while input.framePosition < input.length {
                    try input.read(into: buffer)
                    if buffer.frameLength == 0 { break }
                    try output.write(from: buffer)
                }
                result = .done(sourceFrames: input.length)
            } catch {
                let ns = error as NSError
                NSLog("Utter: AAC encode error (%@ %ld)", ns.domain, ns.code)
                result = .failed
            }
        }
        return result
    }

    /// Can the AAC file be read, and is it roughly as long as the source (≥ 90 %)?
    private static func isPlausible(_ url: URL, sourceFrames: AVAudioFramePosition) -> Bool {
        guard let f = try? AVAudioFile(forReading: url) else { return false }
        let rate = f.fileFormat.sampleRate
        guard rate > 0, f.length > 0 else { return false }
        let seconds = Double(f.length) / rate
        return seconds >= 0.9 * Double(sourceFrames) / 16000
    }

    /// Kept recordings, oldest first.
    func files() -> [URL] {
        let dir = directory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        return PendingFiles.sortedOldestFirst(names).map { dir.appendingPathComponent($0) }
    }

    var count: Int { files().count }

    /// Deletes recordings older than `PendingFiles.maxAge` (time taken from the file name;
    /// names without a valid time do not count as kept recordings and are never touched).
    func removeExpired(now: Date = Date()) {
        let dir = directory
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names {
            if let created = PendingFiles.date(fromName: name), PendingFiles.isExpired(created: created, now: now) {
                OwnFiles.remove(dir.appendingPathComponent(name))
            }
        }
    }

    /// Deletes exactly these files (e.g. those present when the delete dialog was opened).
    func remove(_ urls: [URL]) {
        for url in urls { OwnFiles.remove(url) }
    }
}
