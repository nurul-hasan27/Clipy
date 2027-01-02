import Carbon.HIToolbox
import AppKit
import os

/// Registers a system-wide hotkey using the Carbon Event Manager
/// (the native, reliable mechanism for global shortcuts).
final class GlobalHotkeyManager {

    enum HotkeyError: LocalizedError, Equatable {
        case registrationFailed(OSStatus)
        case conflict

        var errorDescription: String? {
            switch self {
            case .registrationFailed(let status):
                return "Could not register the shortcut (system error \(status))."
            case .conflict:
                return "This shortcut is already in use by another application. Choose a different one in Settings."
            }
        }
    }

    /// Called on the main thread when the hotkey fires.
    var onKeyDown: (() -> Void)?
    /// Called on the main thread when the fixed screenshot shortcut (⌘⇧3) fires.
    /// Passes whether the pointer was used more recently than the keyboard.
    var onScreenshotKeyDown: ((Bool) -> Void)?
    /// Asked on every ⌘⇧3 whether Clipy handles it; false leaves it to macOS.
    var shouldInterceptScreenshot: () -> Bool = { true }

    private var pointerActivity = PointerActivity()

    private var hotKeyRef: EventHotKeyRef?
    private var registeredKey: (keyCode: UInt32, modifiers: UInt32)?
    private var handlerInstalled = false
    private var eventHandlerRef: EventHandlerRef?
    private static let signature = fourCharCode("CLPY")
    private static let hotkeyID: UInt32 = 1

    struct Shortcut: Codable, Equatable {
        var keyCode: UInt32
        var modifiers: UInt32 // Carbon modifier masks

        static let `default` = Shortcut(keyCode: UInt32(kVK_ANSI_V),
                                        modifiers: UInt32(cmdKey | shiftKey))
    }

    /// Fixed system shortcut Clipy takes over for ⌘⇧3 so it can capture only
    /// the focused display instead of every connected display.
    static let screenshotCapture = Shortcut(keyCode: UInt32(kVK_ANSI_3),
                                            modifiers: UInt32(cmdKey | shiftKey))

#if !APPSTORE
    // MARK: Screenshot takeover (CGEventTap)

    /// ⌘⇧3 must be CONSUMED so Apple's native capture-every-display flow does
    /// not additionally run. On current macOS, Carbon `RegisterEventHotKey`
    /// fires alongside the system screenshot shortcut without swallowing it,
    /// so an active CGEventTap is used instead. Creating one requires
    /// Accessibility trust (Clipy already requests it for pasting).
    private var screenshotTap: CFMachPort?
    private var screenshotTapSource: CFRunLoopSource?
    /// Set while our tap is alive; guards against double-registration.
    private var screenshotTapInstalled = false

    /// Installs the consuming ⌘⇧3 event tap. Returns false when Accessibility
    /// is unavailable (the native shortcut then stays fully intact).
    @discardableResult
    func enableScreenshotInterception() -> Bool {
        guard !screenshotTapInstalled else { return true }
        guard PermissionManager.status() else {
            AppLogger.hotkey.info("Screenshot interception skipped: Accessibility not granted yet")
            return false
        }
        let eventMask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, // HID-level: sees (and can consume) system shortcut keys
            place: .headInsertEventTap,
            options: .defaultTap, // active tap — returning nil consumes the key
            eventsOfInterest: eventMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                switch type {
                case .tapDisabledByUserInput, .tapDisabledByTimeout:
                    // The system disables slow taps; re-enable immediately.
                    if let port = Unmanaged<GlobalHotkeyManager>.fromOpaque(userInfo).takeUnretainedValue().screenshotTap {
                        CGEvent.tapEnable(tap: port, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                default:
                    break
                }
                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                let flags = event.flags
                let isCmdShift3 = UInt32(keyCode) == GlobalHotkeyManager.screenshotCapture.keyCode
                    && flags.contains(.maskCommand) && flags.contains(.maskShift)
                    && !flags.contains(.maskControl) && !flags.contains(.maskAlternate)
                if isCmdShift3 && manager.shouldInterceptScreenshot() {
                    let pointerUsedLast = manager.pointerActivity.pointerUsedLast(
                        pointer: event.location,
                        sinceClickOrScroll: PointerActivity.secondsSinceClickOrScroll())
                    DispatchQueue.main.async { manager.onScreenshotKeyDown?(pointerUsedLast) }
                    return nil // consume — native capture-every-display never runs
                }
                if manager.countsAsTyping(keyCode: UInt32(keyCode), flags: flags) {
                    manager.pointerActivity.keyPressed(pointer: event.location)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            AppLogger.hotkey.warning("Screenshot event tap creation failed — native ⌘⇧3 remains active")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        screenshotTap = tap
        screenshotTapSource = source
        screenshotTapInstalled = true
        AppLogger.hotkey.info("Screenshot interception enabled (⌘⇧3 → focused-display capture)")
        return true
    }

    /// Clipy's own shortcut, keys typed into Clipy and the screenshot shortcuts
    /// say nothing about which display the user is working on.
    private func countsAsTyping(keyCode: UInt32, flags: CGEventFlags) -> Bool {
        if NSApp?.keyWindow != nil { return false }
        let modifiers = Self.carbonModifiers(from: NSEvent.ModifierFlags(rawValue: UInt(flags.rawValue)))
        if let registeredKey, registeredKey == (keyCode, modifiers) { return false }
        let screenshotKeys = [kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6].map(UInt32.init)
        return !(screenshotKeys.contains(keyCode) && flags.contains(.maskCommand) && flags.contains(.maskShift))
    }

    /// Switching apps from the keyboard (⌘⇥, Spotlight) counts as typing even
    /// when the tap never saw the keys; clicking a window or the desktop doesn't.
    func appActivated() {
        guard PointerActivity.secondsSinceClickOrScroll() > 1, let pointer = CGEvent(source: nil)?.location else { return }
        pointerActivity.keyPressed(pointer: pointer)
    }

    func disableScreenshotInterception() {
        if let tap = screenshotTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = screenshotTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        screenshotTap = nil
        screenshotTapSource = nil
        screenshotTapInstalled = false
    }

    var isScreenshotRegistered: Bool { screenshotTapInstalled }

    @discardableResult
    func registerScreenshotShortcut(_ shortcut: Shortcut = GlobalHotkeyManager.screenshotCapture) -> HotkeyError? {
        enableScreenshotInterception() ? nil : .registrationFailed(-1)
    }

    func unregisterScreenshotShortcut() {
        disableScreenshotInterception()
    }
#endif

    // MARK: Registration

    @discardableResult
    func register(_ shortcut: Shortcut) -> HotkeyError? {
        unregister()
        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.hotkeyID)
        let status = RegisterEventHotKey(shortcut.keyCode,
                                         shortcut.modifiers,
                                         hotKeyID,
                                         GetApplicationEventTarget(),
                                         0,
                                         &hotKeyRef)
        if status != noErr {
            AppLogger.hotkey.error("Hotkey registration failed: \(status, privacy: .public)")
            let error: HotkeyError = (status == eventHotKeyExistsErr) ? .conflict : .registrationFailed(status)
            return error
        }
        registeredKey = (shortcut.keyCode, shortcut.modifiers)
        AppLogger.hotkey.info("Hotkey registered (key=\(shortcut.keyCode, privacy: .public) mods=\(shortcut.modifiers, privacy: .public))")
        return nil
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
            registeredKey = nil
            AppLogger.hotkey.info("Hotkey unregistered")
        }
    }

    var isRegistered: Bool { hotKeyRef != nil }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return noErr }
            var id = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard err == noErr else { return err }
            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                if id.id == GlobalHotkeyManager.hotkeyID {
                    manager.onKeyDown?()
                }
            }
            return noErr
        }, 1, &eventType, userData, &eventHandlerRef)
        handlerInstalled = (status == noErr)
        if !handlerInstalled {
            AppLogger.hotkey.fault("Failed to install Carbon event handler: \(status, privacy: .public)")
        }
    }

    // MARK: Helpers

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        return carbon
    }

    static func displayString(for shortcut: Shortcut) -> String {
        var parts: [String] = []
        if shortcut.modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if shortcut.modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if shortcut.modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if shortcut.modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        parts.append(Self.keyName(keyCode: shortcut.keyCode))
        return parts.joined()
    }

    /// The keys to press, one label each, in the order people say them.
    static func keycaps(for shortcut: Shortcut) -> [String] {
        let modifiers = [(cmdKey, "⌘"), (controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧")]
        return modifiers.filter { shortcut.modifiers & UInt32($0.0) != 0 }.map(\.1) + [keyName(keyCode: shortcut.keyCode)]
    }

    static func keyName(keyCode: UInt32) -> String {
        let named: [UInt32: String] = [
            UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
            UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
            UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
            UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
            UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
            UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
            UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
            UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
            UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
            UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
            UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
            UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
            UInt32(kVK_ANSI_9): "9",
            UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥",
            UInt32(kVK_Escape): "⎋", UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2",
            UInt32(kVK_F3): "F3", UInt32(kVK_F4): "F4", UInt32(kVK_F5): "F5",
            UInt32(kVK_F6): "F6", UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8",
            UInt32(kVK_F9): "F9", UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11",
            UInt32(kVK_F12): "F12",
            UInt32(kVK_LeftArrow): "←", UInt32(kVK_RightArrow): "→",
            UInt32(kVK_UpArrow): "↑", UInt32(kVK_DownArrow): "↓"
        ]
        return named[keyCode] ?? "Key \(keyCode)"
    }
}

private func fourCharCode(_ string: String) -> OSType {
    var result: OSType = 0
    for char in string.utf8.prefix(4) {
        result = (result << 8) | OSType(char)
    }
    return result
}
