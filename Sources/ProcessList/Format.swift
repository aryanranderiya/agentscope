import Foundation

/// Number formats follow Activity Monitor: binary units, "GB"/"MB", grouped integers.
public enum Format {
    private static let kb = 1024.0, mb = kb * 1024, gb = mb * 1024

    public static func bytes(_ value: UInt64) -> String { bytes(Double(value)) }

    public static func bytes(_ value: Double) -> String {
        if value >= gb { return "\(decimal(value / gb, 2)) GB" }
        if value >= mb { return "\(decimal(value / mb, 1)) MB" }
        if value >= kb { return "\(Int((value / kb).rounded())) KB" }
        return "\(Int(value)) bytes"
    }

    public static func rate(_ perSecond: Double) -> String {
        perSecond < 1 ? "0 B/s" : bytes(perSecond).replacingOccurrences(of: " bytes", with: " B") + "/s"
    }

    public static func watts(_ value: Double) -> String { "\(decimal(value, 1)) W" }

    /// Fixed decimals without String(format:), which is the slowest call in a frame.
    public static func decimal(_ value: Double, _ places: Int) -> String {
        let scale = places == 2 ? 100 : 10
        let scaled = Int((value * Double(scale)).rounded())
        let fraction = scaled % scale
        return "\(scaled / scale).\(places == 2 && fraction < 10 ? "0" : "")\(fraction)"
    }

    public static func integer(_ value: Int) -> String {
        var digits = String(value), grouped = ""
        while digits.count > 3 {
            grouped = "," + digits.suffix(3) + grouped
            digits.removeLast(3)
        }
        return digits + grouped
    }

    public static func since(_ start: Double, now: Double) -> String {
        duration(max(0, now - start))
    }

    public static func duration(_ interval: TimeInterval) -> String {
        let seconds = Int(interval)
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        return hours < 24 ? "\(hours)h \(minutes % 60)m" : "\(hours / 24)d \(hours % 24)h"
    }

    public static func path(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
