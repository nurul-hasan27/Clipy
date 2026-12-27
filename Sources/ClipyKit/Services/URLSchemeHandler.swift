import AppKit

/// Handles clipy:// URL scheme: clipy://toggle, clipy://settings, clipy://guide
/// (also used for automated verification of the panel).
@MainActor
final class URLSchemeHandler {

    /// TEMPORARY diagnostic path for runtime paste verification. Only active
    /// when the process was launched with CLIPY_DIAG=1; inert otherwise.
    static let diagnosticsEnabled = ProcessInfo.processInfo.environment["CLIPY_DIAG"] == "1"

    static func install(toggle: @escaping () -> Void,
                        settings: @escaping () -> Void,
                        guide: @escaping () -> Void,
                        diagnosticPaste: @escaping () -> Void = {},
                        diagnosticKeyV: @escaping () -> Void = {}) {
        let manager = NSAppleEventManager.shared()
        manager.setEventHandler(URLSchemeTarget.shared,
                                andSelector: #selector(URLSchemeTarget.handle(_:withReplyEvent:)),
                                forEventClass: AEEventClass(kInternetEventClass),
                                andEventID: AEEventID(kAEGetURL))
        URLSchemeTarget.shared.onToggle = toggle
        URLSchemeTarget.shared.onSettings = settings
        URLSchemeTarget.shared.onGuide = guide
        URLSchemeTarget.shared.onDiagnosticPaste = diagnosticPaste
        URLSchemeTarget.shared.onDiagnosticKeyV = diagnosticKeyV
    }
}

@MainActor
final class URLSchemeTarget: NSObject {
    static let shared = URLSchemeTarget()
    var onToggle: (() -> Void)?
    var onSettings: (() -> Void)?
    var onGuide: (() -> Void)?
    var onDiagnosticPaste: (() -> Void)?
    var onDiagnosticKeyV: (() -> Void)?

    @objc func handle(_ event: NSAppleEventDescriptor, withReplyEvent reply: NSAppleEventDescriptor) {
        guard let urlString = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: urlString) else { return }
        switch url.host ?? url.absoluteString.replacingOccurrences(of: "clipy://", with: "") {
        case "toggle", "open":
            onToggle?()
        case "settings", "preferences":
            onSettings?()
        case "guide":
            onGuide?()
        case "diag-paste":
            guard URLSchemeHandler.diagnosticsEnabled else {
                AppLogger.ui.warning("diag-paste ignored: diagnostics disabled")
                return
            }
            AppLogger.paste.info("Diag stage=diagPasteRequested")
            onDiagnosticPaste?()
        case "diag-keyv":
            guard URLSchemeHandler.diagnosticsEnabled else {
                AppLogger.ui.warning("diag-keyv ignored: diagnostics disabled")
                return
            }
            AppLogger.ui.info("Diag stage=diagKeyVRequested")
            onDiagnosticKeyV?()
        default:
            AppLogger.ui.warning("Unknown clipy:// URL: host only, no content logged")
        }
    }
}

private let kInternetEventClass = FourCharCode(0x4755524C) // 'GURL'
private let kAEGetURL = FourCharCode(0x4755524C) // 'GURL'
