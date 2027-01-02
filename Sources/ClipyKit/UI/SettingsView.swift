import SwiftUI
import UniformTypeIdentifiers

/// Settings pages, each directly selectable from the sidebar.
enum SettingsCategory: String, CaseIterable, Identifiable {
    case general, appearance, cat, privacy, promise, permissions, backup, maintenance

    /// The promises are the App Store version's; the website version makes its
    /// own on the Permissions page.
    static let allCases: [SettingsCategory] = Edition.isAppStore
        ? [.general, .appearance, .cat, .privacy, .promise, .permissions, .backup, .maintenance]
        : [.general, .appearance, .cat, .privacy, .permissions, .maintenance]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .promise: return "Only on this Mac"
        default: return rawValue.capitalized
        }
    }

    var art: Glyph.Art {
        switch self {
        case .general: return .general
        case .appearance: return .appearance
        case .cat: return .cat
        case .privacy: return .shield
        case .permissions: return .permission
        case .promise: return .laptop
        case .backup: return .trayDown
        case .maintenance: return .wrench
        }
    }

    /// The coloured square behind the icon.
    var badge: [Color] {
        let pair: (UInt32, UInt32)
        switch self {
        case .general: pair = (0xA3A8B2, 0x767B86)
        case .appearance: pair = (0x5B5E68, 0x24262C)
        case .cat: pair = (0xFFAE45, 0xF27A12)
        case .privacy: pair = (0x4FA6FF, 0x0A6CF0)
        case .permissions: pair = (0x5FD17C, 0x1FA24C)
        case .promise: pair = (0x4FD0DC, 0x0C8EA6)
        case .backup: pair = (0xFFCB3D, 0xF09A00)
        case .maintenance: pair = (0x9C8CF8, 0x6A50E0)
        }
        return [.hex(pair.0), .hex(pair.1)]
    }

    /// Window height that suits the page.
    var height: CGFloat {
        switch self {
        case .cat: return 640
        case .general: return 544
        default: return 500
        }
    }
}

/// The Settings window's content: sidebar plus one page.
struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    var onClose: () -> Void
    var onSelect: (SettingsCategory) -> Void
    var onClearHistory: () -> Void
    var onRecordingShortcut: (Bool) -> Void

    static let width: CGFloat = 920

#if APPSTORE && DEBUG
    @State private var selection = ProcessInfo.processInfo.environment["CLIPS_PAGE"].flatMap(SettingsCategory.init) ?? .general
#else
    @State private var selection: SettingsCategory = .general
#endif
    @State private var recording = false
    @State private var confirmClear = false
    @Environment(\.colorScheme) private var colorScheme
    private var palette: Palette { colorScheme.palette }

    var body: some View {
        HStack(spacing: 6) {
            sidebar
            VStack(alignment: .leading, spacing: 0) {
                Text(selection == .backup ? "Move to a new Mac, without a cloud" : selection.title)
                    .font(.system(size: 22, weight: .semibold)).kerning(0.8)
                    .padding(.leading, 20)
                    .padding(.top, 14)
                    .frame(height: 58, alignment: .top)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(showsIndicators: false) {
                    page
                        .padding(EdgeInsets(top: 4, leading: 12, bottom: 16, trailing: 12))
                        .id(selection)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .circular))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(10)
        .font(.system(size: 14))
        .foregroundStyle(palette.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassBackground(radius: GlassWindow.corner))
        .onChange(of: recording) { onRecordingShortcut($0) }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Button(action: onClose) {
                    Circle().fill(Color.hex(0xFF5F57)).frame(width: 14, height: 14)
                }
                .buttonStyle(.plain)
                .help("Close")
                .accessibilityLabel("Close settings")
                Circle().fill(palette.track).frame(width: 14, height: 14)
                Circle().fill(palette.track).frame(width: 14, height: 14)
            }
            .padding(.horizontal, 8)

            VStack(spacing: 3) {
                ForEach(SettingsCategory.allCases) { category in
                    SidebarButton(category: category, isOn: selection == category) { select(category) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 16)
        .frame(width: 204)
        .background(TileBackground(radius: 19))
    }

    private func select(_ category: SettingsCategory) {
        guard category != selection else { return }
        settings.catPreview = nil
        confirmClear = false
        withAnimation(.timingCurve(0.25, 1, 0.4, 1, duration: 0.32)) { selection = category }
        onSelect(category)
    }

    @ViewBuilder
    private var page: some View {
        switch selection {
        case .general: general
        case .appearance: appearance
        case .cat: CatSettingsView(settings: settings)
        case .privacy: privacy
        case .permissions:
#if APPSTORE
            StorePermissionsView()
#else
            PermissionsView()
#endif
        case .promise:
#if APPSTORE
            PromiseView()
#endif
        case .backup:
#if APPSTORE
            BackupView(settings: settings)
#endif
        case .maintenance: maintenance
        }
    }

    // MARK: General

    private var general: some View {
        VStack(spacing: 22) {
            SettingsSection("Startup", note: settings.launchAtLoginStatusIsStuck
                            ? "Allow \(Edition.name) in System Settings → General → Login Items." : nil) {
                SettingsToggle("Launch \(Edition.name) at login", isOn: $settings.launchAtLogin)
            }
            SettingsSection("Global shortcut", note: "Click the keys, then press a new combination. It works from any app.") {
                SettingsRow("Open \(Edition.name)") {
                    HotkeyRecorderView(shortcut: $settings.hotkey, isRecording: $recording)
                }
            }
            SettingsSection("History") {
                SettingsRow("Keep last") {
                    PillMenu(selection: $settings.historyLimit,
                             options: SettingsStore.historyLimitOptions.map { ($0, "\($0) items") } + [(0, "Unlimited")])
                        .accessibilityLabel("Keep last")
                }
            }
#if APPSTORE
            PurchaseSection()
#endif
        }
    }

    // MARK: Appearance

    private var appearance: some View {
        SettingsSection("Theme", note: "System follows the appearance you chose for your Mac.") {
            HStack(spacing: 16) {
                ForEach(SettingsStore.Appearance.allCases, id: \.self) { choice in
                    PictureChoice(title: choice.rawValue.capitalized, isOn: settings.appearance == choice) {
                        settings.appearance = choice
                    } picture: {
                        switch choice {
                        case .light: ThemePicture(dark: false)
                        case .dark: ThemePicture(dark: true)
                        case .system: SplitPicture { ThemePicture(dark: false) } trailing: { ThemePicture(dark: true) }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: Privacy

    private var privacy: some View {
        VStack(spacing: 22) {
            SettingsSection("Capture", note: "Turn off \"Save what I copy\" to pause \(Edition.name). Nothing you copy is recorded until you turn it back on. \(Edition.isAppStore ? "New screenshots are still added." : "Screenshots are still saved.")") {
                SettingsToggle("Save what I copy", isOn: $settings.monitoringEnabled)
                SettingsDivider()
                SettingsRow("Automatically delete items older than") {
                    PillMenu(selection: Binding(
                        get: { settings.retentionDays ?? 0 },
                        set: { settings.retentionDays = $0 == 0 ? nil : $0 }
                    ), options: SettingsStore.retentionOptions.map { ($0.days ?? 0, $0.label) })
                    .accessibilityLabel("Automatically delete items older than")
                }
            }
#if APPSTORE
            PrivateSection(settings: settings)
            SettingsSection("Pictures", note: "Search for words inside screenshots and pictures, and copy them. Your Mac does the reading, so nothing is sent anywhere.") {
                SettingsToggle("Find words in pictures", isOn: $settings.readsPictures)
            }
            LockSection()
#endif
            SettingsSection("Excluded apps", note: "Anything you copy while these apps are in front is never recorded.") {
                ForEach(settings.excludedApps, id: \.self) { bundleID in
                    SettingsRow(AppLookup.name(for: bundleID)) {
                        Button("Remove") { settings.excludedApps.removeAll { $0 == bundleID } }
                            .buttonStyle(PillButtonStyle())
                    }
                    SettingsDivider()
                }
                SettingsRow(settings.excludedApps.isEmpty ? "None" : "Add another app", dimmed: true) {
                    excludeMenu
                }
            }
            SettingsSection("Data") {
                SettingsRow("Where history is stored") {
                    Text(Edition.isAppStore ? "On this Mac, in the app's private folder" : "~/Library/Application Support/Clipy")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondary)
                        .textSelection(.enabled)
                }
                SettingsDivider()
                SettingsRow("Clear saved history") {
                    Button("Open Maintenance") { select(.maintenance) }.buttonStyle(PillButtonStyle())
                }
                if let policy = Edition.privacyPolicy {
                    SettingsDivider()
                    SettingsRow("Privacy policy") {
                        Button("Read it online") { NSWorkspace.shared.open(policy) }.buttonStyle(PillButtonStyle())
                    }
                }
            }
        }
    }

    private var excludeMenu: some View {
        Menu {
            ForEach(AppLookup.running(excluding: settings.excludedApps), id: \.bundleID) { app in
                Button(app.name) { exclude(app.bundleID) }
            }
            Divider()
            Button("Choose…") {
                if let bundleID = AppLookup.choose() { exclude(bundleID) }
            }
        } label: {
            PillLabel(text: "Add an app")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func exclude(_ bundleID: String) {
        guard !settings.excludedApps.contains(bundleID) else { return }
        settings.excludedApps.append(bundleID)
    }

    // MARK: Maintenance

    private var maintenance: some View {
        VStack(spacing: 22) {
            SettingsSection("Data", note: "Everything is stored locally on this Mac. Nothing is ever uploaded.") {
                if confirmClear {
                    SettingsRow("Delete every clip that isn't pinned? This can't be undone.") {
                        HStack(spacing: 8) {
                            Button("Cancel") { confirmClear = false }.buttonStyle(PillButtonStyle())
                            Button("Clear") {
                                onClearHistory()
                                confirmClear = false
                            }
                            .buttonStyle(PillButtonStyle(fill: Palette.danger))
                        }
                    }
                } else {
                    SettingsRow("Clipboard history") {
                        Button("Clear History…") { confirmClear = true }.buttonStyle(PillButtonStyle())
                    }
                }
            }
            SettingsSection("Application", note: "Stops saving what you copy and exits \(Edition.name). Your history stays on disk.") {
                SettingsRow("\(Edition.name) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")") {
                    Button("Quit \(Edition.name)") { NSApp.terminate(nil) }.buttonStyle(PillButtonStyle())
                }
            }
        }
    }
}

// MARK: - Permissions

#if APPSTORE
/// What the app keeps, and what it never does. The first part is read from the
/// Mac itself, so it stays true whatever the texts say.
private struct PromiseView: View {
    @State private var stored = "…"
    @Environment(\.colorScheme) private var colorScheme

    /// Apple's sandbox blocks every connection unless the app was signed with
    /// permission to make them.
    private static let isOffline: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        func has(_ key: String) -> Bool { SecTaskCopyValueForEntitlement(task, key as CFString, nil) as? Bool == true }
        return has("com.apple.security.app-sandbox")
            && !has("com.apple.security.network.client") && !has("com.apple.security.network.server")
    }()

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 26) {
                BadgeIcon(art: .guideOffline, fill: GuideTint.green, size: 104, radius: 30, glyph: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Internet access").font(.system(size: 15)).foregroundStyle(colorScheme.palette.secondary)
                    HStack(spacing: 14) {
                        Circle().fill(Color.hex(0x2DBE5B)).frame(width: 13, height: 13)
                            .background(Circle().fill(Color.hex(0x2DBE5B, 0.22)).padding(-5))
                            .padding(.leading, 5)
                        Text(Self.isOffline ? "Blocked by macOS" : "Not used").font(.system(size: 38, weight: .semibold)).kerning(0.1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28)
            .frame(height: 168)
            .background(TileBackground(radius: 18))
            .accessibilityElement(children: .combine)
            SettingsRow("Kept on this Mac") { Text(stored).fontWeight(.semibold) }
                .background(TileBackground(radius: 14))
            VStack(spacing: 0) {
                fact(.noPerson, GuideTint.blue, "No account", "Nothing to sign up for. We don’t know who you are.")
                SettingsDivider(inset: 0)
                fact(.hidden, GuideTint.purple, "No tracking", "No analytics, no ads, and nothing sent to us.")
                SettingsDivider(inset: 0)
                fact(.paidOnce, GuideTint.orange, "Pay once", "One payment after the free trial. No subscription.")
            }
            .background(TileBackground(radius: 14))
        }
        .task { stored = await Task.detached { Self.measure() }.value }
    }

    private func fact(_ art: Glyph.Art, _ fill: [Color], _ title: String, _ detail: String) -> some View {
        HStack(spacing: 13) {
            BadgeIcon(art: art, fill: fill, size: 28, radius: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.semibold)
                SettingsNote(detail)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 55)
        .accessibilityElement(children: .combine)
    }

    private nonisolated static func measure() -> String {
        let files = FileManager.default
        let folder = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("History")
        let clips = (try? files.contentsOfDirectory(atPath: folder.appendingPathComponent("items").path))?.count ?? 0
        var bytes = 0
        let all = files.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        while let url = all?.nextObject() as? URL {
            bytes += (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        }
        return "\(clips) \(clips == 1 ? "clip" : "clips"), \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))"
    }
}

/// Everything the Mac has to allow, in one place.
private struct StorePermissionsView: View {
    @State private var access = ClipboardAccess.state

    var body: some View {
        VStack(spacing: 22) {
            SettingsSection("Saving what you copy", note: access == .allowed ? nil
                            : "Find \(Edition.name) in the list and change Ask to Allow. Until then, nothing you copy is saved.") {
                SettingsRow(access == .allowed ? "Allowed by your Mac" : "Your Mac doesn't allow it yet") {
                    if access == .allowed {
                        TickMark(size: 20)
                    } else {
                        Button("Open System Settings") { ClipboardAccess.ask(); ClipboardAccess.openSettings() }.buttonStyle(PillButtonStyle())
                    }
                }
            }
#if PASTE_FOR_YOU
            PastingSection()
#endif
            ScreenshotsView()
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in access = ClipboardAccess.state }
    }
}

/// Keeps the clips behind Touch ID.
private struct PrivateSection: View {
    @ObservedObject var settings: SettingsStore

    var body: some View {
        SettingsSection("Private mode", note: "Nothing you copy is saved while it's on. It's in the menu bar too.") {
            if settings.isPrivate {
                TimelineView(.periodic(from: .now, by: 1)) { now in
                    SettingsRow(PrivateMode.left(settings.privateUntil, at: now.date).map { "On, \($0) left" } ?? "On") {
                        Button("Turn off") { settings.privateUntil = nil }.buttonStyle(PillButtonStyle())
                    }
                }
            } else {
                SettingsRow("Stop saving for") {
                    HStack(spacing: 8) {
                        ForEach(PrivateMode.choices.indices, id: \.self) { index in
                            let choice = PrivateMode.choices[index]
                            Button(choice.title) { settings.privateUntil = PrivateMode.end(after: choice.minutes) }.buttonStyle(PillButtonStyle())
                        }
                    }
                }
            }
        }
    }
}

private struct LockSection: View {
    @ObservedObject private var lock = ClipLock.shared

    var body: some View {
        SettingsSection("Lock", note: "Your clips stay hidden until you use \(lock.hasTouchID ? "Touch ID or " : "")your Mac's password. They lock again when your Mac sleeps.") {
            SettingsToggle("Lock my clips", isOn: Binding(get: { lock.isOn }, set: { on in Task { await lock.set(on) } }))
            if lock.isOn {
                SettingsDivider()
                SettingsRow("Ask again") {
                    PillMenu(selection: $lock.wait, options: ClipLock.waits).accessibilityLabel("Ask again")
                }
            }
        }
    }
}

/// Saves the history to a file and reads it back.
private struct BackupView: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject private var backup = BackupCenter.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                MacPicture()
                SwirlArrow().frame(width: 62, height: 23)
                filePicture
                SwirlArrow().frame(width: 62, height: 23)
                MacPicture()
            }
            .accessibilityHidden(true)
            Text("Save your history to a file. You decide where it goes.").font(.system(size: 15)).frame(height: 22).padding(.top, 28)
            Group {
                switch backup.state {
                case .idle: Color.clear
                case .saving:
                    if let part = backup.progress {
                        HStack(spacing: 12) {
                            Capsule().fill(colorScheme.palette.button).frame(width: 180, height: 6)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(LinearGradient(colors: [.hex(0xFFC22E), .hex(0xF5750F)], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(6, 180 * part), height: 6)
                                }
                            Text("Saving…").fontWeight(.semibold)
                        }
                    } else {
                        HStack(spacing: 9) { ProgressView().controlSize(.small); Text("Restoring…").fontWeight(.semibold) }
                    }
                case .done: HStack(spacing: 8) { TickMark(size: 20); Text("Done").fontWeight(.semibold) }
                case .cannotOpen: problem("This file can’t be opened")
                case .cannotSave: problem("The backup couldn’t be saved")
                }
            }
            .frame(height: 60)
            HStack(spacing: 12) {
                Button("Save a Backup…") { backup.save() }.buttonStyle(GuideButtonStyle(isPrimary: true))
                Button("Restore…") { backup.restore() }.buttonStyle(PillButtonStyle(height: 34, textSize: 14))
            }
            .disabled(backup.state == .saving)
            .opacity(backup.state == .saving ? 0.45 : 1)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 405)
        .overlay(alignment: .bottom) {
            SettingsNote("The file isn’t locked, so keep it somewhere safe. Files and screenshots you copied stay where they are. Move those yourself.")
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
                .padding(.bottom, 16)
        }
        .background(TileBackground(radius: 18))
        .onAppear { act(backup.state) }
        .onChange(of: backup.state) { act($0) }
    }

    private func act(_ state: BackupCenter.State) {
        switch state {
        case .idle: settings.catPreview = .wash
        case .done: settings.catPreview = .stretch
        default: settings.catPreview = .loaf
        }
    }

    private func problem(_ text: String) -> some View {
        HStack(spacing: 8) {
            Glyph(art: .bang, size: 15).foregroundStyle(.white).frame(width: 20, height: 20).background(Circle().fill(Color.hex(0xD9531E)))
            Text(text).fontWeight(.semibold)
        }
        .accessibilityElement(children: .combine)
    }

    private var filePicture: some View {
        UnevenRoundedRectangle(cornerRadii: .init(topLeading: 8, bottomLeading: 8, bottomTrailing: 8, topTrailing: 21))
            .fill(LinearGradient(colors: [.white, .hex(0xE9EEF7)], startPoint: .top, endPoint: .bottom))
            .frame(width: 66, height: 83)
            .shadow(color: .hex(0x0A1432, 0.3), radius: 7, y: 6)
            .overlay(AppMark(size: 37, radius: 8.5).environment(\.colorScheme, .light).offset(y: 2))
    }
}

/// A small Mac with the panel open.
private struct MacPicture: View {
    @Environment(\.colorScheme) private var colorScheme
    private static let dots: [UInt32] = [0xFFC22E, 0x3B97FF, 0xFF5C86, 0xF2A65E, 0x3FBF68, 0x35BBD3, 0xA36BF5, 0xFFC22E]

    var body: some View {
        let isDark = colorScheme == .dark
        VStack(spacing: 0) {
            ZStack {
                wallpaper(isDark: isDark)
                VStack(spacing: 2.2) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: 2.2) {
                            ForEach(0..<4, id: \.self) { column in
                                RoundedRectangle(cornerRadius: 3.7).fill(.white.opacity(isDark ? 0.17 : 0.72))
                                    .overlay(alignment: .topLeading) {
                                        Circle().fill(Color.hex(Self.dots[row * 4 + column])).frame(width: 4, height: 4).padding(2)
                                    }
                            }
                        }
                    }
                }
                .padding(3.3)
                .frame(width: 74, height: 44)
                .background(RoundedRectangle(cornerRadius: 6.3).fill(isDark ? Color.hex(0x1A1C28, 0.66) : .hex(0xF4F8FF, 0.62)))
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
            .padding(3)
            .background(UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6).fill(Color.hex(0x15161B)))
            .frame(width: 126, height: 83)
            Capsule().fill(LinearGradient(colors: [.hex(0xE9ECF1), .hex(0x7F8591)], startPoint: .top, endPoint: .bottom)).frame(width: 150, height: 7)
        }
        .frame(width: 150, height: 90)
    }

    private static let hills = [
        "M0 430 C180 330 330 400 480 350 C660 290 800 420 960 370 C1140 310 1290 400 1440 340 V900 H0Z",
        "M0 520 C220 420 380 540 590 470 C800 400 960 540 1160 470 C1290 425 1380 460 1440 480 V900 H0Z",
        "M0 600 C160 640 340 520 560 590 C780 660 940 540 1130 600 C1270 645 1370 590 1440 570 V900 H0Z",
        "M0 740 C240 640 430 740 680 700 C900 665 1080 760 1440 670 V900 H0Z",
        "M0 830 C300 770 520 850 800 815 C1050 785 1240 850 1440 800 V900 H0Z"
    ].map { Path(SVGPath.parse($0)) }
    private static let day: [(UInt32, UInt32)] = [(0xCFE0FB, 0x8DB4EE), (0xA9C8FA, 0x6A98E6), (0x86B4F8, 0x4379D2), (0x5C97EC, 0x2C62B8), (0x3D78CE, 0x1D4A92)]
    private static let night: [(UInt32, UInt32)] = [(0x4A6BE6, 0x1C328F), (0x3050C4, 0x15276F), (0x213C9E, 0x0F1C56), (0x172C78, 0x0A143F), (0x0F1E54, 0x060C28)]

    /// The design's desktop: a sun, or a moon, over five hills.
    private func wallpaper(isDark: Bool) -> some View {
        Canvas { context, size in
            let sky = isDark ? [Color.hex(0x04060F), .hex(0x2C2A78)] : [.hex(0x7DB6EE), .hex(0xFFE0C6)]
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.62)))
            let scale = max(size.width / 1440, size.height / 780)
            context.translateBy(x: (size.width - 1440 * scale) / 2, y: (size.height - 780 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: 0, y: -120)
            context.fill(Path(ellipseIn: CGRect(x: 104, y: 174, width: 132, height: 132)), with: .color(.hex(isDark ? 0xE9EDFF : 0xFFF4DC)))
            for (hill, colors) in zip(Self.hills, isDark ? Self.night : Self.day) {
                let box = hill.boundingRect
                context.fill(hill, with: .linearGradient(Gradient(colors: [.hex(colors.0), .hex(colors.1)]), startPoint: box.origin,
                                                         endPoint: CGPoint(x: box.minX, y: box.minY + box.height * 0.7)))
            }
        }
    }
}

/// Where new screenshots come from and where they're kept.
struct ScreenshotsView: View {
    @ObservedObject private var folder = ScreenshotFolder.shared

    var body: some View {
        VStack(spacing: 22) {
            SettingsSection("Screenshots", note: folder.url == nil ? "Choose the folder where your Mac saves screenshots, usually Desktop. New ones then move to Pictures › \(Edition.name) and show up in your history. Anything your Mac saves straight to Pictures › \(Edition.name) is added too."
                            : "New screenshots are moved to the second folder. Choose \"Don't move\" to leave them where your Mac saved them.") {
                row("Find them in", folder.url, none: "Not chosen", clear: "Stop", onClear: folder.forget, choose: folder.choose)
                if folder.url != nil {
                    SettingsDivider()
                    row("Keep them in", folder.keep, none: "The same folder", clear: "Don't move", onClear: folder.leaveInPlace, choose: folder.chooseKeep)
                }
            }
        }
    }

    private func row(_ title: String, _ url: URL?, none: String, clear: String,
                     onClear: @escaping () -> Void, choose: @escaping () -> Void) -> some View {
        SettingsRow(title) {
            HStack(spacing: 8) {
                FolderName(url: url, none: none)
                if url != nil { Button(clear, action: onClear).buttonStyle(PillButtonStyle()) }
                Button(url == nil ? "Choose…" : "Change…", action: choose).buttonStyle(PillButtonStyle())
            }
        }
    }
}

private struct FolderName: View {
    let url: URL?
    let none: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(url.map { FileManager.default.displayName(atPath: $0.path) } ?? none)
            .foregroundStyle(colorScheme.palette.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(url?.path ?? "")
    }
}

/// The free trial or the purchase, and a way to pay before the trial ends.
private struct PurchaseSection: View {
    @ObservedObject private var shop = Shop.shared

    var body: some View {
        switch shop.access {
        case .checking, .new: EmptyView() // the setup guide offers the trial
        case .trial(let end):
            SettingsSection("Free trial", note: "One payment\(shop.price.map { " of \($0)" } ?? "") keeps everything working after the trial. No subscription.") {
                SettingsRow(Self.left(until: end, now: Date())) { button("Pay Once") }
            }
        case .ended:
            SettingsSection("Free trial", note: "Your clips are still on this Mac. One payment opens them again, for good.") {
                SettingsRow("Your free trial has ended") { button("Pay Once") }
            }
        case .owned:
            SettingsSection("Purchase") {
                SettingsRow("Paid. \(Edition.name) is yours for good.") { TickMark(size: 20) }
            }
        }
    }

    private func button(_ title: String) -> some View {
        Button(title) { PanelGate.showOffer() }.buttonStyle(PillButtonStyle())
    }

    static func left(until end: Date, now: Date) -> String {
        let days = Int((end.timeIntervalSince(now) / 86_400).rounded(.up))
        return days > 1 ? "\(days) days left" : "Last day"
    }
}

#if PASTE_FOR_YOU
/// Lets people allow pasting later, if they skipped it in the guide.
private struct PastingSection: View {
    @State private var canPaste = PermissionManager.status()

    @State private var wants = Edition.wantsPasting
    /// System Settings was opened from here.
    @State private var hasAsked = false

    var body: some View {
        SettingsSection("Pasting", note: !wants ? "Picking a clip copies it. Then press ⌘V where you want it."
                        : canPaste ? "Pick a clip and it's pasted where you were typing."
                        : "Until your Mac allows it, picking a clip copies it and you press ⌘V. \(Edition.name) only presses ⌘V. It can't see what you type.") {
            SettingsRow("When I pick a clip") {
                SegmentedPill(selection: Binding(get: { wants }, set: { wants = $0; Edition.wantsPasting = $0 }),
                              options: [(true, "Paste it for me"), (false, "I'll press ⌘V")])
            }
            if wants {
                SettingsDivider()
                SettingsRow(canPaste ? "Allowed by your Mac" : "Your Mac doesn't allow it yet") {
                    if canPaste {
                        TickMark(size: 20)
                    } else {
                        Button("Open System Settings") {
                            PermissionManager.promptForAccessibility()
                            PermissionManager.openAccessibilitySettings()
                            hasAsked = true
                        }
                        .buttonStyle(PillButtonStyle())
                    }
                }
                if !canPaste, hasAsked {
                    SettingsDivider()
                    SettingsRow("Already allowed it? Restart to check again") {
                        Button("Restart \(Edition.name)") { Relaunch.now(backTo: "settings") }.buttonStyle(PillButtonStyle())
                    }
                }
                if !canPaste, MacVersion.hasLongApproval {
                    SettingsNote("Click + and pick \(Edition.name), then Override System Protections. Click OK on the five warnings, then Allow, and enter your Mac's password.")
                        .padding(.horizontal, 14).padding(.bottom, 12)
                }
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in canPaste = PermissionManager.status() }
    }
}
#endif
#else
/// Live permission status with a way to grant each one.
struct PermissionsView: View {
    @State private var canPaste = PermissionManager.status()
    @State private var canRecord = PermissionManager.canRecordScreen

    var body: some View {
        VStack(spacing: 22) {
            SettingsSection("Accessibility") {
                status(canPaste,
                       title: canPaste ? "Accessibility enabled" : "Accessibility needed to paste",
                       detail: canPaste ? "\(Edition.name) can paste history items directly into your apps."
                           : "Without it, choosing a clip only copies it.") {
                    PermissionManager.openAccessibilitySettings()
                }
            }
            SettingsSection("Screen Recording") {
                status(canRecord,
                       title: canRecord ? "Screen Recording enabled" : "Screen Recording is off",
                       detail: canRecord ? "With several displays, ⇧⌘3 captures only the one you're using."
                           : "Optional. Lets ⇧⌘3 capture only the display you're using.") {
                    PermissionManager.requestScreenRecording()
                }
            }
            SettingsSection("Your privacy") {
                fact(.offline, "No network access. Clipboard data never leaves your Mac.")
                SettingsDivider()
                fact(.unseen, "No analytics, no telemetry, no accounts.")
                SettingsDivider()
                fact(.drive, "History is stored only in your home folder.")
            }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            canPaste = PermissionManager.status()
            canRecord = PermissionManager.canRecordScreen
        }
    }

    private func status(_ granted: Bool, title: String, detail: String, grant: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Glyph(art: granted ? .check : .bang)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(granted ? Palette.success : Palette.warning))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.semibold)
                SettingsNote(detail)
            }
            Spacer(minLength: 8)
            if !granted { Button("Open Settings", action: grant).buttonStyle(PillButtonStyle()) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func fact(_ art: Glyph.Art, _ text: String) -> some View {
        HStack(spacing: 14) {
            Glyph(art: art)
            Text(text)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
    }
}
#endif

// MARK: - Cat

/// The cat's coat, whether it shows, and what it does through the day.
struct CatSettingsView: View {
    @ObservedObject var settings: SettingsStore
    /// Slot whose mood is being tried on the window's cat.
    @State private var selectedSlot: Int?
    @Environment(\.colorScheme) private var colorScheme
    private var palette: Palette { colorScheme.palette }
    private var coat: CatCoat { settings.catCoat.resolved(dark: colorScheme == .dark) }

    private static let day = Color.hex(0xA9CBE8)
    private static let night = Color.hex(0x262A52)

    var body: some View {
        VStack(spacing: 22) {
            SettingsSection("Character") {
                HStack(spacing: 16) {
                    coatChoice(.auto, "Match theme") {
                        SplitPicture { portrait(.black, on: Self.day) } trailing: { portrait(.cream, on: Self.night) }
                    }
                    coatChoice(.black, "Black") { portrait(.black, on: Self.day) }
                    coatChoice(.cream, "Cream") { portrait(.cream, on: Self.night) }
                }
                .padding(16)
            }
            SettingsSection {
                SettingsToggle("Show the cat on the window", isOn: $settings.showCat)
            }
            SettingsSection("Mood", note: moodNote) {
                SettingsRow("Choose the mood") {
                    SegmentedPill(selection: mode, options: [
                        (.random, "Random"), (.clock, "Time of day"), (.fixed, "Always the same")
                    ])
                }
                if settings.catMode == .random {
                    SettingsDivider()
                    SettingsRow("Try it") {
                        Button("Show another") { settings.drawRandomCat() }.buttonStyle(PillButtonStyle())
                    }
                }
            }
            switch settings.catMode {
            case .random: EmptyView()
            case .clock:
                VStack(alignment: .leading, spacing: 8) {
                    SettingsHeading("Cat clock")
                    TimelineView(.everyMinute) { timeline in
                        clock(minute: CatClock.minute(of: timeline.date))
                    }
                }
            case .fixed: moodPicker
            }
        }
    }

    private var mode: Binding<CatMode> {
        Binding(get: { settings.catMode }, set: { mode in
            // "Always the same" starts from whatever the cat is doing now.
            if mode == .fixed && settings.catMode != .fixed { settings.catFixedPose = settings.catPose() }
            settings.catPreview = nil
            selectedSlot = nil
            settings.catMode = mode
        })
    }

    private var moodNote: String {
        switch settings.catMode {
        case .random: return "A new mood each time you open \(Edition.name). Relaxing, drowsy or sleeping about half the time; washing, stretching or playful the rest."
        case .clock: return "The mood follows the times below."
        case .fixed: return "The cat keeps the mood you pick below."
        }
    }

    private var moodPicker: some View {
        SettingsSection {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 3), spacing: 16) {
                ForEach(CatPose.allCases) { pose in
                    PictureChoice(title: pose.title, isOn: settings.catFixedPose == pose,
                                  action: { settings.catFixedPose = pose }) {
                        portrait(coat, on: coat == .black ? Self.day : Self.night, pose: pose)
                    }
                }
            }
            .padding(16)
        }
    }

    private func coatChoice<P: View>(_ choice: SettingsStore.CatCoatChoice, _ title: String,
                                     @ViewBuilder picture: () -> P) -> some View {
        PictureChoice(title: title, isOn: settings.catCoat == choice, action: { settings.catCoat = choice }, picture: picture)
    }

    private func portrait(_ coat: CatCoat, on background: Color, pose: CatPose = .loaf) -> some View {
        background.overlay(alignment: .top) {
            CatView(pose: pose, coat: coat, scale: 0.68).offset(x: -13, y: 9)
        }
    }

    // MARK: Clock

    private func clock(minute: Int) -> some View {
        let current = CatClock.current(in: settings.catSlots, at: minute)?.id
        return VStack(spacing: 0) {
            timeline(minute: minute, current: current)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(settings.catSlots) { slot in
                    slotTile(slot, isNow: slot.id == current, isOn: slot.id == (selectedSlot ?? current))
                }
            }
            .padding(3)
            .padding(-3)
            .padding(.top, 12)
            HStack {
                Button("Add a time") {
                    let result = CatClock.adding(to: settings.catSlots)
                    withAnimation { settings.catSlots = result.slots }
                    tryOn(result.added)
                }
                Spacer()
                Button("Reset to default") {
                    settings.catSlots = CatClock.defaultSlots
                    settings.catPreview = nil
                    selectedSlot = nil
                }
            }
            .buttonStyle(PillButtonStyle())
            .padding(.top, 12)
        }
    }

    private func timeline(minute: Int, current: Int?) -> some View {
        VStack(spacing: 2) {
            GeometryReader { geo in
                let unit = geo.size.width / CGFloat(CatClock.minutesPerDay)
                ZStack(alignment: .topLeading) {
                    Capsule().fill(palette.track).frame(height: 32)
                    ForEach(CatClock.segments(for: settings.catSlots), id: \.start) { segment in
                        let length = segment.end - segment.start
                        Text(length >= 150 ? segment.slot.pose.title : "")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .frame(width: max(2, CGFloat(length) * unit - 4), height: 28)
                            .background(Capsule().fill(segment.slot.id == current ? palette.selected : palette.tile))
                            .offset(x: CGFloat(segment.start) * unit + 2, y: 2)
                    }
                    Path { p in
                        p.move(to: CGPoint(x: 6, y: 0))
                        p.addLine(to: CGPoint(x: 11.5, y: 7.5))
                        p.addLine(to: CGPoint(x: 0.5, y: 7.5))
                        p.closeSubpath()
                    }
                    .fill(palette.accent)
                    .offset(x: CGFloat(minute) * unit - 6, y: 34)
                }
            }
            .frame(height: 43)
            HStack {
                ForEach(Array(["12 AM", "6 AM", "12 PM", "6 PM", "12 AM"].enumerated()), id: \.offset) { index, label in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(label)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(palette.secondary)
            .padding(.horizontal, 4)
        }
        .accessibilityHidden(true) // the tiles below say the same
    }

    private func slotTile(_ slot: CatSlot, isNow: Bool, isOn: Bool) -> some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                Color.clear.frame(height: 100)
                Rectangle().fill(palette.tile)
                    .overlay(alignment: .top) { Rectangle().fill(palette.rim).frame(height: 1) }
            }
            CatView(pose: slot.pose, coat: coat, scale: 0.7).padding(.top, 35)
            VStack(alignment: .leading, spacing: 6) {
                if isNow {
                    Text("Now")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(Capsule().fill(palette.accent))
                }
                Spacer(minLength: 0)
                PillMenu(selection: poseBinding(slot), options: CatPose.allCases.map { ($0, $0.title) })
                    .accessibilityLabel("Mood")
                HStack {
                    DatePicker("Start time", selection: timeBinding(slot), displayedComponents: .hourAndMinute)
                        .datePickerStyle(.field)
                        .labelsHidden()
                        .font(.system(size: 13))
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule().fill(palette.button))
                    Spacer(minLength: 0)
                    if settings.catSlots.count > 1 {
                        Button {
                            selectedSlot = nil
                            settings.catPreview = nil
                            withAnimation { settings.catSlots.removeAll { $0.id == slot.id } }
                        } label: { Glyph(art: .minus) }
                            .buttonStyle(RoundButtonStyle())
                            .accessibilityLabel("Remove this time")
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 186)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .circular))
        .background(ClipTileBackground(radius: 22, tint: .clear, isSelected: isOn))
        .contentShape(Rectangle())
        .onTapGesture { tryOn(slot) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Show the cat \(slot.pose.title.lowercased())") { tryOn(slot) }
    }

    /// Shows a slot's mood on the window's cat.
    private func tryOn(_ slot: CatSlot) {
        selectedSlot = slot.id
        settings.catPreview = slot.pose
    }

    private func poseBinding(_ slot: CatSlot) -> Binding<CatPose> {
        Binding(get: { slot.pose }, set: { pose in
            update(slot.id) { $0.pose = pose }
        })
    }

    private func timeBinding(_ slot: CatSlot) -> Binding<Date> {
        let midnight = Calendar.current.startOfDay(for: Date())
        return Binding(
            get: { Calendar.current.date(bySettingHour: slot.at / 60, minute: slot.at % 60, second: 0, of: midnight) ?? midnight },
            set: { date in update(slot.id) { $0.at = CatClock.minute(of: date) } })
    }

    private func update(_ id: Int, _ change: (inout CatSlot) -> Void) {
        guard let index = settings.catSlots.firstIndex(where: { $0.id == id }) else { return }
        var slot = settings.catSlots[index]
        change(&slot)
        guard slot != settings.catSlots[index] else { return }
        settings.catSlots[index] = slot
        tryOn(slot)
    }
}

// MARK: - Building blocks

private struct SidebarButton: View {
    let category: SettingsCategory
    let isOn: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Glyph(art: category.art, size: category == .general ? 16 : 15)
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .circular)
                        .fill(LinearGradient(colors: category.badge, startPoint: .top, endPoint: .bottom)))
                Text(category.title).font(.system(size: 14, weight: .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(isOn ? .white : colorScheme.palette.ink)
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background {
                if isOn {
                    ControlBackground(radius: 10, fill: Palette.primary)
                } else if hovered {
                    RoundedRectangle(cornerRadius: 10, style: .circular).fill(colorScheme.palette.track)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SettingsHeading: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .padding(.leading, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SettingsNote: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(colorScheme.palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A titled group of rows on one tile.
private struct SettingsSection<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title { SettingsHeading(title) }
            VStack(spacing: 0) { content }
                .background(TileBackground(radius: 14))
            if let note { SettingsNote(note).padding(.horizontal, 16) }
        }
    }
}

private struct SettingsRow<Control: View>: View {
    let title: String
    var dimmed = false
    @ViewBuilder var control: Control
    @Environment(\.colorScheme) private var colorScheme

    init(_ title: String, dimmed: Bool = false, @ViewBuilder control: () -> Control) {
        self.title = title
        self.dimmed = dimmed
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 16) {
            Text(title).foregroundStyle(dimmed ? colorScheme.palette.secondary : colorScheme.palette.ink)
            Spacer(minLength: 0)
            control
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
    }
}

private struct SettingsToggle: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        SettingsRow(title) {
            Toggle(title, isOn: $isOn).toggleStyle(GlassToggleStyle())
        }
    }
}

private struct SettingsDivider: View {
    var inset: CGFloat = 16
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle().fill(colorScheme.palette.hairline).frame(height: 1).padding(.horizontal, inset)
    }
}

private struct PillLabel: View {
    let text: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.system(size: 13))
            Glyph(art: .chevron)
        }
        .foregroundStyle(colorScheme.palette.ink)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(ControlBackground(radius: 13))
        .contentShape(Capsule())
    }
}

/// A few choices side by side, like the panel's tabs.
private struct SegmentedPill<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    @Namespace private var namespace
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                Button {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) { selection = value }
                } label: {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .fixedSize()
                        .padding(.horizontal, 14)
                        .frame(height: 26)
                        .background {
                            if selection == value {
                                ControlBackground(radius: 13).matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(colorScheme.palette.track))
    }
}

/// Pop-up menu drawn as a pill.
private struct PillMenu<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]

    var body: some View {
        Menu {
            Picker("", selection: $selection) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            PillLabel(text: options.first { $0.0 == selection }?.1 ?? "\(selection)")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// A picture with a caption that can be chosen.
private struct PictureChoice<Picture: View>: View {
    let title: String
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder var picture: Picture
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                picture
                    .frame(maxWidth: .infinity)
                    .frame(height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .circular))
                    .overlay {
                        RoundedRectangle(cornerRadius: isOn ? 19 : 17, style: .circular)
                            .strokeBorder(isOn ? colorScheme.palette.accent : colorScheme.palette.hairline, lineWidth: isOn ? 3 : 1)
                            .padding(isOn ? -3 : -1)
                    }
                Text(title).font(.system(size: 14))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Left half of one picture, right half of another.
private struct SplitPicture<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack {
            leading
            trailing.mask(HStack(spacing: 0) { Color.clear; Color.black })
        }
    }
}

/// Miniature of the clipboard panel in one appearance.
private struct ThemePicture: View {
    let dark: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: dark ? [.hex(0x171C3D), .hex(0x30345F)] : [.hex(0xA9CBE8), .hex(0x86A4CF)],
                               startPoint: .top, endPoint: .bottom)
                RoundedRectangle(cornerRadius: 12, style: .circular)
                    .fill(dark ? Color.hex(0x464868, 0.85) : .hex(0xFAFBFF, 0.78))
                    .frame(width: w * 0.64, height: 76)
                    .offset(x: w * 0.18, y: 15)
                ForEach(0..<6, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 5, style: .circular)
                        .fill(.white.opacity(dark ? 0.22 : 0.95))
                        .frame(width: w * 0.16, height: 20)
                        .offset(x: w * (0.23 + 0.19 * CGFloat(i % 3)), y: i < 3 ? 31 : 57)
                }
            }
        }
    }
}

/// App names for the exclusion list, which stores bundle identifiers.
@MainActor
private enum AppLookup {
    static func name(for bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func running(excluding excluded: [String]) -> [(bundleID: String, name: String)] {
        var seen = Set(excluded + [Bundle.main.bundleIdentifier ?? ""])
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return (id, app.localizedName ?? id)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "Exclude"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Bundle(url: url)?.bundleIdentifier
    }
}
