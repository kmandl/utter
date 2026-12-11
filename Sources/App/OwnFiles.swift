import Foundation

/// The only place in Utter that deletes files. Every call is checked against `DeletionPolicy`:
/// only Utter's own recordings in the temporary folder and in its own pending folder. Everything else is
/// refused and logged – even if a programming error passes a wrong path.
///
/// Rule (see the project rules): `FileManager.removeItem`, `trashItem`, `unlink` etc. exist only here.
/// `test.sh` aborts if they show up anywhere else in `Sources/`.
enum OwnFiles {
    /// - Returns: true if the file was deleted or did not exist at all.
    @discardableResult
    static func remove(_ url: URL) -> Bool {
        let fm = FileManager.default
        guard url.isFileURL else {
            NSLog("Utter: refused to delete non-file URL")
            return false
        }
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let temp = fm.temporaryDirectory.resolvingSymlinksInPath().path
        let pending = PendingStore.directoryURL.resolvingSymlinksInPath().path
        guard DeletionPolicy.isAllowed(parentDir: parent, name: url.lastPathComponent,
                                       tempDir: temp, pendingDir: pending) else {
            NSLog("Utter: refused to delete a file that is not one of Utter's own recordings: %@", url.lastPathComponent)
            return false
        }
        // Only regular files (no folders, no symlinks to anything else).
        if let type = try? fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType,
           type != .typeRegular {
            NSLog("Utter: refused to delete non-regular file: %@", url.lastPathComponent)
            return false
        }
        do {
            try fm.removeItem(at: url)
            return true
        } catch {
            return !fm.fileExists(atPath: url.path)
        }
    }
}
