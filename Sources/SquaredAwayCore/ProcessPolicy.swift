import Foundation
import Darwin

/// Process-wide settings the engine depends on, applied once when the first engine is created.
enum ProcessPolicy {
    /// SR-A1: with dataless materialization off, no syscall in this process can download an iCloud
    /// placeholder, so invariant 6 is enforced by the kernel, not only by the engine's own care.
    /// Applies to the whole app: an undownloaded file reads as an error instead of starting a download.
    static let placeholdersStayInTheCloud: Bool =
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0

    /// Called before any change: refuses to run if the policy could not be set.
    static func requireSafeProcess() throws {
        guard placeholdersStayInTheCloud else {
            throw SquaredAwayError.unsafeEnvironment(reason: "macOS refused to stop iCloud downloads for this process, so nothing will be changed.")
        }
    }
}
