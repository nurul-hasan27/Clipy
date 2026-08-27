import SwiftUI

/// Settings categories — direct icon-button navigation.
/// There is deliberately NO TabView/toolbar here: on macOS SwiftUI's TabView
/// renders its tabs as an NSToolbar, which overflows into a ">>" menu for five
/// labeled items ("Navigation Tab Bar"). These icons switch pages directly.
enum SettingsCategory: String, CaseIterable, Identifiable {
    case general
    case appearance
    case privacy
    case permissions
    case maintenance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .privacy: return "Privacy"
        case .permissions: return "Permissions"
        case .maintenance: return "Maintenance"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .privacy: return "lock.shield"
        case .permissions: return "checkmark.shield"
        case .maintenance: return "wrench.and.screwdriver"
        }
    }
}

/// Native settings window with General / Appearance / Privacy / Permissions /
/// Maintenance pages reachable via directly clickable icon buttons.
struct SettingsView: View {
    @ObservedObject var settings: SettingsStore
    @State private var selection: SettingsCategory = .general
    @State private var hotkeyError: String?
    @State private var recording = false
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 0) {
            navigationHeader
            Divider().opacity(0.5)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity) // fills the existing 500×420 window exactly
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Direct icon navigation

    /// Horizontal row of directly clickable category icons — no intermediate
    /// bar, submenu, dropdown or overflow control.
    private var navigationHeader: some View {
        HStack(spacing: 4) {
            ForEach(SettingsCategory.allCases) { category in
                navigationButton(category)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func navigationButton(_ category: SettingsCategory) -> some View {
        let isOn = selection == category
        return Button {
            withAnimation(.easeOut(duration: 0.12)) { selection = category }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: category.symbolName)
                    .font(.system(size: 15, weight: .medium))
                    .frame(height: 18)
                Text(category.title)
                    .font(.system(size: 9.5, weight: isOn ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(isOn ? Color.white : Color.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isOn ? Color.accentColor : Color.primary.opacity(0.045))
            )
        }
        .buttonStyle(.plain)
        .help(category.title)
        .accessibilityLabel("\(category.title) settings")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch selection {
        case .general: generalTab.padding(20)
        case .appearance: appearanceTab.padding(20)
        case .privacy: privacyTab.padding(20)
        case .permissions: permissionsTab.padding(20)
        case .maintenance: maintenanceTab.padding(20)
        }
    }

    // MARK: General

    private var generalTab: some View {
        Form {
            Section("Startup") {
                Toggle("Launch Clipy at login", isOn: $settings.launchAtLogin)
                if settings.launchAtLoginStatusIsStuck {
                    Label("Enable in System Settings → General → Login Items", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
            Section("Global Shortcut") {
                HotkeyRecorderView(shortcut: $settings.hotkey, isRecording: $recording, error: hotkeyError)
                Text("Press ⌘⇧V (default) from any app to open your clipboard history.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let hotkeyError {
                    Label(hotkeyError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            Section("History") {
                Picker("Keep last", selection: $settings.historyLimit) {
                    ForEach(SettingsStore.historyLimitOptions, id: \.self) { n in
                        Text("\(n) items").tag(n)
                    }
                    Text("Unlimited").tag(0)
                }
                Text("Pinned items are never removed automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Pasting") {
                Toggle("Paste immediately after selecting an item", isOn: $settings.pasteAfterSelection)
                Toggle("Restore my previous clipboard after pasting", isOn: $settings.restoreClipboardAfterPaste)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.hotkey) { _ in
            NotificationCenter.default.post(name: .clipyHotkeyChanged, object: nil)
        }
    }

    // MARK: Appearance

    private var appearanceTab: some View {
        Form {
            Section("Theme") {
                Picker("Appearance", selection: $settings.appearance) {
                    Text("System").tag(SettingsStore.Appearance.system)
                    Text("Light").tag(SettingsStore.Appearance.light)
                    Text("Dark").tag(SettingsStore.Appearance.dark)
                }
                .pickerStyle(.segmented)
            }
            Section {
                Text("Clipy follows macOS design conventions and looks sharp on Retina displays.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Privacy

    private var privacyTab: some View {
        Form {
            Section("Monitoring") {
                Toggle("Capture clipboard changes", isOn: $settings.monitoringEnabled)
                    .onChange(of: settings.monitoringEnabled) { _ in
                        NotificationCenter.default.post(name: .clipyMonitoringChanged, object: nil)
                    }
                Picker("Automatically delete items older than", selection: Binding(
                    get: { settings.retentionDays ?? 0 },
                    set: { settings.retentionDays = $0 == 0 ? nil : $0 }
                )) {
                    ForEach(SettingsStore.retentionOptions, id: \.days) { option in
                        Text(option.label).tag(option.days ?? 0)
                    }
                }
            }
            Section("Excluded Applications") {
                Text("Clips copied while these apps are frontmost are never recorded:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if settings.excludedApps.isEmpty {
                    Text("None")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(settings.excludedApps, id: \.self) { app in
                        HStack {
                            Text(app).font(.callout)
                            Spacer()
                            Button("Remove") {
                                settings.excludedApps.removeAll { $0 == app }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            Section("Data") {
                Text("History lives locally in ~/Library/Application Support/Clipy. Clear it from the Maintenance tab.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Maintenance

    /// Home of the actions that used to live in the status-item menu:
    /// Pause/Resume Monitoring, Clear History and Quit Clipy.
    private var maintenanceTab: some View {
        Form {
            Section("Monitoring") {
                Button {
                    settings.monitoringEnabled.toggle()
                    NotificationCenter.default.post(name: .clipyMonitoringChanged, object: nil)
                } label: {
                    Label(settings.monitoringEnabled ? "Pause Monitoring" : "Resume Monitoring",
                          systemImage: settings.monitoringEnabled ? "pause.circle" : "play.circle")
                }
                Text(settings.monitoringEnabled
                     ? "Clipboard changes are currently being captured."
                     : "Monitoring is paused — nothing is captured until you resume.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Data") {
                Button("Clear History…", role: .destructive) { confirmClear = true }
                Text("Everything is stored locally on this Mac. Nothing is ever uploaded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Application") {
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Quit Clipy", systemImage: "power")
                }
                Text("Stops monitoring and exits Clipy. Your history stays on disk.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Clear clipboard history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Delete All Items", role: .destructive) {
                NotificationCenter.default.post(name: .clipyClearHistory, object: nil)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes every item in your clipboard history. Pinned items are kept.")
        }
    }

    // MARK: Permissions

    private var permissionsTab: some View {
        PermissionsView()
    }
}

extension Notification.Name {
    static let clipyHotkeyChanged = Notification.Name("com.clipy.hotkeyChanged")
    static let clipyClearHistory = Notification.Name("com.clipy.clearHistory")
    static let clipyMonitoringChanged = Notification.Name("com.clipy.monitoringChanged")
}

/// Accessibility permission explainer + status.
struct PermissionsView: View {
    @State private var granted = PermissionManager.status()

    var body: some View {
        Form {
            Section("Accessibility") {
                HStack(spacing: 12) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle")
                        .font(.system(size: 28))
                        .foregroundStyle(granted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(granted ? "Accessibility enabled" : "Accessibility required for pasting")
                            .font(.headline)
                        Text(granted
                             ? "Clipy can paste history items directly into your apps."
                             : "macOS requires permission so Clipy can press ⌘V in the app you were using. Without it, selecting an item still copies it — you paste manually with ⌘V.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if !granted {
                    Button("Open Accessibility Settings") {
                        PermissionManager.openAccessibilitySettings()
                        PermissionManager.observeUntilGranted { ok in
                            Task { @MainActor in granted = ok }
                        }
                    }
                    .controlSize(.large)
                }
            }
            Section("Privacy") {
                Label("No network access — clipboard data never leaves your Mac", systemImage: "wifi.slash")
                Label("No analytics, no telemetry, no accounts", systemImage: "eye.slash")
                Label("History is stored only in your home folder", systemImage: "internaldrive")
            }
        }
        .formStyle(.grouped)
        .onAppear { granted = PermissionManager.status() }
    }
}
