import Foundation

/// The single rule for what Utter may delete. Utter deletes only its own recordings:
/// - in the temp folder: exactly `utter-<UUID>.wav` / `utter-<UUID>.m4a` (`RecordingFiles.isRecording`);
/// - in its own folder `…/Application Support/Utter/Pending`: saved recordings
///   (`pending-<time>-<UUID>[.mode].wav|.m4a`) and their intermediate file `….converting.m4a`.
/// Everything else – other folders, subfolders, other names – is forbidden.
///
/// Checked by `OwnFiles.remove` (app) before every deletion. Pure, no file system: testable.
enum DeletionPolicy {
    /// - Parameters:
    ///   - parentDir: folder containing the file (symlinks resolved).
    ///   - name: file name (last path component).
    ///   - tempDir / pendingDir: the two allowed folders (symlinks resolved).
    static func isAllowed(parentDir: String, name: String, tempDir: String, pendingDir: String) -> Bool {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return false }
        let parent = normalized(parentDir)
        guard !parent.isEmpty, parent != "/" else { return false }
        if parent == normalized(tempDir) {
            return RecordingFiles.isRecording(name)
        }
        if parent == normalized(pendingDir) {
            return PendingFiles.isPendingName(name) || PendingFiles.isConvertingName(name)
        }
        return false
    }

    /// Without a trailing slash (except for "/"), so that `/tmp/x` and `/tmp/x/` are equal.
    static func normalized(_ path: String) -> String {
        var p = path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }
}
