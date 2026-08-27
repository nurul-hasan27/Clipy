import AppKit
import os

enum AppLogger {
    static let subsystem = Bundle.main.bundleIdentifier ?? "com.clipy.app"
    static let clipboard = Logger(subsystem: subsystem, category: "clipboard")
    static let store = Logger(subsystem: subsystem, category: "store")
    static let paste = Logger(subsystem: subsystem, category: "paste")
    static let hotkey = Logger(subsystem: subsystem, category: "hotkey")
    static let ui = Logger(subsystem: subsystem, category: "ui")
    static let capture = Logger(subsystem: subsystem, category: "capture")

    /// Privacy rule: NEVER log clipboard content — only type names and sizes.
    static func describe(_ result: ClipboardCapture.Result) -> String {
        "type=\(result.type.rawValue) types=\(result.pasteboardTypeCount) bytes=\(result.payload.approximateByteSize)"
    }
}
