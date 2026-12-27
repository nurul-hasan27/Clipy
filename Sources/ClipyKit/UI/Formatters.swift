import Foundation

enum Formatters {
    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    private static let bytes = ByteCountFormatter()

    static func timeAgo(from date: Date, reference: Date = Date()) -> String {
        let interval = reference.timeIntervalSince(date)
        if interval < 60 { return "now" }
        return relative.localizedString(for: date, relativeTo: reference)
    }

    private static let weekday: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE")
        return f
    }()

    private static let dayMonth: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return f
    }()

    /// Compact age for a card's corner: "now", "9 min", "3 hr", "Fri", "12 Dec".
    static func shortAge(from date: Date, reference: Date = Date()) -> String {
        let seconds = reference.timeIntervalSince(date)
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60)) min"
        case ..<86_400: return "\(Int(seconds / 3600)) hr"
        case ..<(6 * 86_400): return weekday.string(from: date)
        default: return dayMonth.string(from: date)
        }
    }

    static func byteString(_ count: Int) -> String {
        bytes.string(fromByteCount: Int64(count))
    }

    static func characterString(_ count: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        let n = f.string(from: NSNumber(value: count)) ?? "\(count)"
        return n + (count == 1 ? " character" : " characters")
    }
}
