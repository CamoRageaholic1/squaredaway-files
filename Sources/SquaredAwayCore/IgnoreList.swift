import Foundation

/// System bookkeeping that is never user content: hidden from the tree, never counted, never planned.
enum IgnoreList {
    private static let names: Set<String> = [
        ".DS_Store", ".localized", "Icon\r", ".apdisk", ".VolumeIcon.icns",
        ".Spotlight-V100", ".fseventsd", ".Trashes", ".TemporaryItems", ".DocumentRevisions-V100",
        ".PKInstallSandboxManager", ".PKInstallSandboxManager-SystemSoftware",
        ".HFS+ Private Directory Data\r", ".journal", ".journal_info_block", ".hotfiles.btree",
        // Time Machine
        "Backups.backupdb", ".Backups.backupdb", "MobileBackups", ".MobileBackups", ".timemachine",
        ".com.apple.timemachine.donotpresent", ".com.apple.timemachine.supported",
    ]

    /// APFS Time Machine destinations hold one folder per backup, e.g. "2026-11-27-231500.backup".
    private static let timeMachineSnapshot = try! NSRegularExpression(
        pattern: #"^\d{4}-\d{2}-\d{2}-\d{6}\.(backup|previous|inprogress|interrupted)$"#)

    static func shouldIgnore(_ name: String) -> Bool {
        if Paths.hasBytePrefix(name, "._") { return true }   // AppleDouble files on non-APFS drives
        if names.contains(name) { return true }
        let range = NSRange(name.startIndex..., in: name)
        return timeMachineSnapshot.firstMatch(in: name, range: range) != nil
    }
}
