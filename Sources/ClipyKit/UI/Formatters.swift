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
