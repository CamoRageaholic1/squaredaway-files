import Foundation
import CryptoKit

/// A 128-bit fingerprint of one issued preview item (SEC-049). The registry keeps this instead of the item
/// itself: about 40 bytes per item rather than the whole item list of every preview ever shown. Apply
/// recomputes it from the item it is handed, so any edit (operation, rule, blockers, source snapshot) or an
/// item that was never issued is rejected exactly as before.
struct PlanSeal: Hashable, Sendable {
    let high: UInt64
    let low: UInt64
    /// Position in the issued preview: issued order is apply order.
    let position: Int

    init(_ item: PlanItem, position: Int) {
        var bytes = Data()
        func add(_ s: String) {
            var n = UInt32(s.utf8.count).littleEndian
            withUnsafeBytes(of: &n) { bytes.append(contentsOf: $0) }
            bytes.append(contentsOf: s.utf8)
        }
        func add(_ i: Int64) { var v = i.littleEndian; withUnsafeBytes(of: &v) { bytes.append(contentsOf: $0) } }
        func add(_ u: UInt64) { var v = u.littleEndian; withUnsafeBytes(of: &v) { bytes.append(contentsOf: $0) } }
        func add(_ url: URL) { add(url.absoluteString) }

        add(item.id.uuidString)
        add(item.ruleID.uuidString)
        switch item.op {
        case .move(let from, let to): add("move"); add(from); add(to)
        case .rename(let from, let to): add("rename"); add(from); add(to)
        case .addTag(let url, let tag): add("addTag"); add(url); add(tag)
        case .trash(let url): add("trash"); add(url)
        }
        add(Int64(item.issues.count))
        for issue in item.issues {
            switch issue {
            case .destinationExists(let url): add("destinationExists"); add(url)
            case .cannotApply(let reason): add("cannotApply"); add(reason)
            default: add(String(describing: issue))
            }
        }
        if let s = item.expectedSource {
            add("snapshot"); add(s.device); add(s.fileID); add(s.size)
            add(s.modifiedNanoseconds); add(s.changedNanoseconds); add(s.kind.rawValue)
            add(s.volume?.uuidString ?? "no volume")   // AS-052: the volume is part of what was previewed
        } else {
            add("no snapshot")
        }
        let digest = Array(SHA256.hash(data: bytes))
        high = digest[0..<8].reduce(0) { $0 << 8 | UInt64($1) }
        low = digest[8..<16].reduce(0) { $0 << 8 | UInt64($1) }
        self.position = position
    }

    /// Same item content (position is checked separately).
    func matches(_ other: PlanSeal) -> Bool { high == other.high && low == other.low }
}
