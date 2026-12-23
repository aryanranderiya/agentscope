import Engine
import Foundation

/// Decides when the Mac is short of memory enough to say so.
///
/// Compressing idle memory is normal. Compressing and uncompressing the same amount at once means programs in use no longer fit:
/// that costs CPU cores and is what makes everything lag, long before macOS itself reports a problem.
public struct MemoryWatch {
    public enum State: Equatable {
        case fine, tight, thrashing
    }

    /// Memory packed and unpacked at once, averaged over the window.
    public static let thrashing = 300.0 * 1024 * 1024
    static let window: TimeInterval = 60
    static let quietBetweenWarnings: TimeInterval = 30 * 60

    public private(set) var state = State.fine
    public private(set) var churn = 0.0
    private var readings: [(at: Double, churn: Double)] = []
    private var lastWarning: Double?

    public init() {}

    /// Returns true when a warning is due: thrashing for a whole window, and none given lately.
    public mutating func add(_ snapshot: Snapshot) -> Bool {
        let now = snapshot.takenAt, memory = snapshot.system.memory
        readings.append((now, memory.churnPerSec))
        // One reading older than the window stays, so the readings always span it.
        while readings.count > 2, now - readings[1].at >= Self.window { readings.removeFirst() }
        churn = readings.reduce(0) { $0 + $1.churn } / Double(readings.count)
        let spansWindow = now - readings[0].at >= Self.window
        state = churn >= Self.thrashing && spansWindow ? .thrashing : memory.pressureLevel == .normal ? .fine : .tight
        guard state == .thrashing, lastWarning.map({ now - $0 >= Self.quietBetweenWarnings }) ?? true else { return false }
        lastWarning = now
        return true
    }

    /// The chat to look at first, and what closing the quiet ones would give back.
    public static func advice(_ snapshot: Snapshot) -> String {
        let agents = snapshot.groups.filter { $0.kind == .agent }
        var parts: [String] = []
        if let heaviest = agents.filter({ $0.quietFor(now: snapshot.takenAt) == nil }).max(by: { $0.memoryBytes < $1.memoryBytes }) {
            parts.append("“\(heaviest.title)” uses the most of any chat: \(Format.bytes(heaviest.memoryBytes)).")
        }
        let quiet = agents.filter { $0.quietFor(now: snapshot.takenAt) != nil }
        if !quiet.isEmpty {
            let bytes = quiet.reduce(UInt64(0)) { $0 + $1.memoryBytes }
            parts.append("Closing \(quiet.count) quiet chat\(quiet.count == 1 ? "" : "s") would free \(Format.bytes(bytes)).")
        }
        return parts.joined(separator: " ")
    }
}

public extension Group {
    /// A chat counts as quiet after this long without activity.
    static let quietAfter: TimeInterval = 30 * 60

    /// How long a chat has done nothing, once that is long enough to matter.
    func quietFor(now: Double) -> TimeInterval? {
        guard kind == .agent, let since = agent?.quietSince, now - since >= Self.quietAfter else { return nil }
        return now - since
    }
}
