import SwiftUI
import Combine

/// The main clipboard panel content: search, category filters, card grid.
struct ClipboardHistoryView: View {
    @ObservedObject var viewModel: ClipboardPanelViewModel
    @ObservedObject var store: ClipboardStore
    /// Live Accessibility-trust state; drives the auto-paste banner.
    @ObservedObject var accessibility: AccessibilityMonitor
    /// Incremented each time the panel is shown; triggers search focus + thumbnail refresh.
    var showToken: Int

    @FocusState private var searchFocused: Bool
    @State private var thumbnails: [UUID: NSImage] = [:]
    @Environment(\.colorScheme) private var colorScheme

    private let cardHeight: CGFloat = 168
    private let gridSpacing: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            header
            if !accessibility.isTrusted {
                accessibilityBanner
            }
            filterBar
            Divider().opacity(0.5)
            content
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: ClipyTheme.panelCorner, style: .continuous))
        .onChange(of: showToken) { _ in
            searchFocused = true
            accessibility.refresh()
            refreshThumbnails()
        }
        .onAppear {
            searchFocused = true
            refreshThumbnails()
        }
    }

    /// Persistent, actionable guidance while auto-paste is unavailable.
    /// Never shown once Accessibility is granted.
    private var accessibilityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.shield")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)
            Text("Auto-paste needs Accessibility")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Button {
                PermissionManager.openAccessibilitySettings()
            } label: {
                Text("Grant Access")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(Color.orange.opacity(0.18)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Grant Accessibility access in System Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.10))
        .accessibilityElement(children: .combine)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Search clipboard…", text: $viewModel.query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searchFocused)
                .accessibilityLabel("Search clipboard history")
            if !viewModel.query.isEmpty {
                Button {
                    viewModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            filterChip(nil, label: "All")
            filterChip(.text, label: "Text")
            filterChip(.image, label: "Images")
            filterChip(.url, label: "Links")
            filterChip(.files, label: "Files")
            filterChip(.screenshot, label: "Screenshots")
            Spacer()
            if store.isLoading {
                ProgressControl()
            } else {
                Text("\(viewModel.visibleItems.count) item\(viewModel.visibleItems.count == 1 ? "" : "s")")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func filterChip(_ category: ClipboardContentType?, label: String) -> some View {
        let isOn = viewModel.category == category
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { viewModel.category = category }
        } label: {
            HStack(spacing: 5) {
                if let category {
                    Circle()
                        .fill(ClipyTheme.accent(for: category))
                        .frame(width: 6, height: 6)
                }
                Text(label)
                    .font(.system(size: 11.5, weight: isOn ? .semibold : .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule().fill(isOn ? Color.primary.opacity(0.10) : Color.primary.opacity(0.04))
            )
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter: \(label)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if store.isLoading {
            VStack(spacing: 10) {
                ProgressControl()
                Text("Loading history…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.visibleItems.isEmpty {
            emptyState
        } else {
            cardGrid
        }
    }

    private var cardGrid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(
                    columns: gridColumns,
                    spacing: gridSpacing
                ) {
                    ForEach(Array(viewModel.visibleItems.enumerated()), id: \.element.id) { index, item in
                        ClipboardCardView(
                            item: item,
                            isSelected: index == viewModel.selectedIndex,
                            thumbnail: thumbnails[item.id],
                            onClick: { viewModel.paste(item: item) },
                            onCopyAgain: { viewModel.copy(item: item) },
                            onPin: { viewModel.togglePin(item: item) },
                            onDelete: { viewModel.delete(item: item) }
                        )
                        .frame(height: cardHeight)
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            // Scroll adjustment happens ONLY for keyboard-driven selection changes.
            // Pointer movement never mutates selection, so it can never scroll here.
            .onChange(of: viewModel.selectedIndex) { _ in
                if let item = viewModel.selectedItem {
                    proxy.scrollTo(item.id, anchor: .center)
                }
            }
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { updateColumns(width: geo.size.width) }
                    .onChange(of: geo.size.width) { width in
                        updateColumns(width: width)
                    }
            }
        )
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gridSpacing), count: viewModel.columns)
    }

    private func updateColumns(width: CGFloat) {
        let computed = max(2, Int((width + gridSpacing) / (172 + gridSpacing)))
        if computed != viewModel.columns {
            viewModel.columns = computed
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(ClipyTheme.accent(for: .text).opacity(0.12))
                    .frame(width: 64, height: 64)
                Image(systemName: store.items.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(ClipyTheme.accent(for: .text))
            }
            Text(store.items.isEmpty ? "Your clipboard history is empty" : "No matches")
                .font(.system(size: 14, weight: .semibold))
            Text(store.items.isEmpty
                 ? "Copy anything — text, links, images or files — and it will appear here."
                 : "Try a different search or filter.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 14) {
            keyHint(key: "↑↓←→", label: "Navigate")
            keyHint(key: "↩", label: "Paste")
            keyHint(key: "⌫", label: "Delete")
            keyHint(key: "esc", label: "Close")
            Spacer()
            Text("Clipy · stays on this Mac")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.03))
    }

    private func keyHint(key: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.07)))
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Background & thumbnails

    private var panelBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: ClipyTheme.panelCorner, style: .continuous)
                .fill(.regularMaterial)
            RoundedRectangle(cornerRadius: ClipyTheme.panelCorner, style: .continuous)
                .fill(colorScheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.22))
        }
    }

    private func refreshThumbnails() {
        let pending = store.items.filter {
            ($0.type == .image || $0.type == .files || $0.type == .screenshot) && thumbnails[$0.id] == nil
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
                for await (id, image) in group where image != nil {
                    thumbnails[id] = image
                }
            }
        }
    }
}

private struct ProgressControl: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
    }
}
