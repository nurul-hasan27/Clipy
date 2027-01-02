import SwiftUI

/// Panel geometry shared by the view and its window.
enum PanelLayout {
    static let width: CGFloat = 780
    static let corner: CGFloat = 30
    static let padding: CGFloat = 14
    static let gridSpacing: CGFloat = 10
    static let bannerHeight: CGFloat = 40
    static let emptyHeight: CGFloat = 168
    private static let maxGridHeight: CGFloat = 512 // three rows
    static let headerHeight: CGFloat = 32
    static let headerGap: CGFloat = 16
    private static let chrome: CGFloat = headerHeight + headerGap + padding * 2

    /// The panel hugs its content: one header row, then the grid or empty state.
    static func height(itemCount: Int, columns: Int, showsBanner: Bool, extra: CGFloat = 0) -> CGFloat {
        let content: CGFloat
        if itemCount == 0 {
            content = emptyHeight
        } else {
            let rows = CGFloat((itemCount + max(columns, 1) - 1) / max(columns, 1))
            content = min(rows * (ClipboardCardView.height + gridSpacing) - gridSpacing, maxGridHeight)
        }
        return chrome + content + (showsBanner ? bannerHeight + 10 : 0) + extra
    }
}

/// The main clipboard panel: search and category tabs in one row, card grid.
struct ClipboardHistoryView: View {
    @ObservedObject var viewModel: ClipboardPanelViewModel
    @ObservedObject var store: ClipboardStore
    @ObservedObject var settings: SettingsStore
    /// Live Accessibility-trust state; drives the auto-paste banner.
    @ObservedObject var accessibility: AccessibilityMonitor
#if APPSTORE
    @ObservedObject var gate: PanelGate
#endif
    /// Incremented each time the panel is shown; triggers search focus + thumbnail refresh.
    var showToken: Int

    /// The tile under the pointer. Purely visual: it never moves the selection.
    @State private var hoveredClip: ClipboardItem.ID?
    @FocusState private var searchFocused: Bool
    @State private var pictures: [UUID: ClipPicture] = [:]
    @State private var formats: [UUID: RichText] = [:]
    @Environment(\.colorScheme) private var colorScheme
    private var palette: Palette { colorScheme.palette }

    private static let tabs: [(label: String, filter: ClipFilter)] = [
        ("All", .all), ("Text", .type(.text)), ("Links", .type(.url)), ("Images", .type(.image)),
        ("Files", .type(.files)), ("Pinned", .pinned)
    ]
    private static let tabWidth: CGFloat = 58

    var body: some View {
        Group {
#if APPSTORE
            if gate.card != nil {
                PanelGateView(gate: gate)
            } else {
                VStack(spacing: 0) {
                    header
                    PanelBanners(settings: settings, gate: gate)
                    content
                }
            }
#else
            VStack(spacing: 0) {
                header
                if !accessibility.isTrusted { accessibilityBanner }
                content
            }
#endif
        }
        .padding(PanelLayout.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(palette.ink)
        .background(GlassBackground(radius: PanelLayout.corner))
        .onChange(of: showToken) { _ in
            searchFocused = true
            accessibility.refresh()
            refreshLooks()
        }
        .onChange(of: store.items.first?.id) { _ in refreshLooks() }
        .onAppear {
            searchFocused = true
            refreshLooks()
        }
    }

    // MARK: Header

    private var header: some View {
        ZStack {
            searchField.frame(maxWidth: .infinity, alignment: .leading)
            tabBar
        }
        .frame(height: PanelLayout.headerHeight)
        .padding(.bottom, PanelLayout.headerGap)
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Glyph(art: .search, size: 15).foregroundStyle(palette.secondary)
            TextField("", text: $viewModel.query)
                .textFieldStyle(.plain)
                .background(alignment: .leading) {
                    // A system prompt is dimmed further than the design's.
                    if viewModel.query.isEmpty { Text("Search").foregroundStyle(palette.secondary).accessibilityHidden(true) }
                }
                .font(.system(size: 14))
                .focused($searchFocused)
                .accessibilityLabel("Search clipboard")
            if !viewModel.query.isEmpty {
                Button { viewModel.query = "" } label: {
                    Glyph(art: .clear, size: 11).frame(width: 20, height: 20).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(palette.secondary)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 7)
        .frame(width: 184, height: 32)
        .background(Capsule().fill(palette.track))
    }

    private var tabBar: some View {
        let selected = Self.tabs.firstIndex { $0.filter == viewModel.filter } ?? 0
        return ZStack(alignment: .leading) {
            Capsule().fill(palette.track)
            ControlBackground(radius: 13)
                .frame(width: Self.tabWidth - 4, height: 26)
                .offset(x: CGFloat(selected) * Self.tabWidth + 2)
                .animation(.spring(response: 0.36, dampingFraction: 0.72), value: selected)
            HStack(spacing: 0) {
                ForEach(Self.tabs, id: \.label) { tab in
                    Button { viewModel.filter = tab.filter } label: {
                        Text(tab.label)
                            .font(.system(size: 13, weight: .medium))
                            .fixedSize()
                            .frame(width: Self.tabWidth, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Filter: \(tab.label)")
                    .accessibilityAddTraits(viewModel.filter == tab.filter ? .isSelected : [])
                }
            }
        }
        .frame(width: Self.tabWidth * CGFloat(Self.tabs.count), height: 30)
    }

#if !APPSTORE
    /// Persistent, actionable guidance while auto-paste is unavailable.
    /// Never shown once Accessibility is granted.
    private var accessibilityBanner: some View {
        HStack(spacing: 12) {
            Glyph(art: .shield)
            Text("Allow Accessibility so \(Edition.name) can paste for you.")
                .font(.system(size: 14))
            Spacer(minLength: 8)
            Button("Grant Access") { PermissionManager.openAccessibilitySettings() }
                .buttonStyle(PillButtonStyle(fill: Palette.primary))
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: PanelLayout.bannerHeight)
        .background(TileBackground(radius: PanelLayout.bannerHeight / 2))
        .padding(.bottom, 10)
    }

#endif

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if store.isLoading {
            ProgressView().controlSize(.small).frame(height: PanelLayout.emptyHeight)
        } else if viewModel.visibleItems.isEmpty {
            emptyState
        } else {
            cardGrid
        }
    }

    private var cardGrid: some View {
        // A tile that's gone can't report the pointer leaving.
        let hovered = viewModel.visibleItems.contains { $0.id == hoveredClip } ? hoveredClip : nil
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PanelLayout.gridSpacing), count: viewModel.columns),
                          spacing: PanelLayout.gridSpacing) {
                    ForEach(Array(viewModel.visibleItems.enumerated()), id: \.element.id) { index, item in
                        ClipboardCardView(
                            item: item,
                            isSelected: index == viewModel.selectedIndex,
                            isHovered: item.id == hovered,
                            isAnotherHovered: hovered != nil && item.id != hovered,
                            look: look(of: item),
                            onClick: { viewModel.paste(item: item) },
                            onCopyAgain: { viewModel.copy(item: item) },
                            onCopyText: { viewModel.copyText(of: item) },
                            onPin: { viewModel.togglePin(item: item) },
                            onDelete: { viewModel.delete(item: item) },
                            onHover: { inside in
                                if inside { hoveredClip = item.id } else if hoveredClip == item.id { hoveredClip = nil }
                            }
                        )
                        .id(item.id)
                    }
                }
                .padding(6) // room for the selection ring, also on a lifted tile
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .circular))
            .padding(-6)
            // Scroll adjustment happens ONLY for keyboard-driven selection changes.
            // Pointer movement never mutates selection, so it can never scroll here.
            .onChange(of: viewModel.selectedIndex) { _ in
                if let item = viewModel.selectedItem { proxy.scrollTo(item.id) }
            }
            .onChange(of: showToken) { _ in
                hoveredClip = nil
                if let first = viewModel.visibleItems.first { proxy.scrollTo(first.id, anchor: .bottom) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Text(emptyText.title)
                .font(.system(size: 18, weight: .semibold))
            Text(emptyText.hint)
                .font(.system(size: 14))
                .foregroundStyle(palette.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: PanelLayout.emptyHeight)
        .accessibilityElement(children: .combine)
    }

    private var emptyText: (title: String, hint: String) {
        if store.items.isEmpty { return ("Nothing copied yet", "Copy something with ⌘C and it will wait for you here.") }
        if viewModel.filter == .pinned, !store.items.contains(where: \.isPinned) {
            return ("Nothing pinned yet", "Point at a clip and click its pin to keep it here.")
        }
        return ("No clips found", "Try a shorter word or another tab.")
    }

    // MARK: Looks

    private func look(of item: ClipboardItem) -> ClipLook {
        let rich = formats[item.id]
        return ClipLook(kind: ClipKindCache.kind(of: item, rich: rich),
                        rich: rich, picture: pictures[item.id])
    }

    /// Loads thumbnails and formatting that aren't in memory yet.
    private func refreshLooks() {
        let pending = store.items.filter {
            ($0.type == .image || $0.type == .files || $0.type == .screenshot) && pictures[$0.id] == nil
        }
        let unread = store.items.filter { $0.type == .richText && formats[$0.id] == nil }
        if !unread.isEmpty {
            Task {
                for item in unread where formats[item.id] == nil {
                    guard let payload = await store.payload(for: item) else { continue }
                    let rich = await Task.detached(priority: .userInitiated) { RichText(payload) }.value
                    if let rich { formats[item.id] = rich }
                }
            }
        }
        guard !pending.isEmpty else { return }
        Task {
            // Generate concurrently; Quick Look runs off-main inside
            // ThumbnailService, so cards appear as soon as each is ready.
            await withTaskGroup(of: (UUID, NSImage?).self) { group in
                for item in pending {
                    group.addTask {
                        (item.id, await store.thumbnail(for: item))
                    }
                }
                for await (id, image) in group {
                    if let image { pictures[id] = ClipPicture(image) }
                }
            }
        }
    }
}

/// Remembers each clip's kind, so scrolling doesn't re-read its text.
@MainActor
private enum ClipKindCache {
    private struct Key: Hashable { let id: UUID, isRead: Bool }
    private static var kinds: [Key: ClipKind] = [:]

    static func kind(of item: ClipboardItem, rich: RichText?) -> ClipKind {
        let key = Key(id: item.id, isRead: rich != nil)
        if let kind = kinds[key] { return kind }
        if kinds.count > 4_000 { kinds.removeAll() }
        let kind = ClipKind.of(item, rich: rich)
        kinds[key] = kind
        return kind
    }
}
