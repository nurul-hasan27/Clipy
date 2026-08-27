import SwiftUI

/// A single clipboard history card.
struct ClipboardCardView: View {
    let item: ClipboardItem
    let isSelected: Bool
    let thumbnail: NSImage?
    let onClick: () -> Void
    let onCopyAgain: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    @State private var hovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            previewArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .frame(maxWidth: .infinity)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: ClipyTheme.cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: ClipyTheme.cardCorner, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isSelected ? 2 : 1)
        )
        .scaleEffect(isSelected ? 1.02 : 1.0)
        .shadow(color: .black.opacity(isSelected ? 0.18 : 0.06), radius: isSelected ? 8 : 3, y: 2)
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isSelected)
        // Hover is purely visual — it must never drive selection or scrolling.
        .onHover { hovering in
            hovered = hovering
        }
        .contentShape(RoundedRectangle(cornerRadius: ClipyTheme.cardCorner, style: .continuous))
        .onTapGesture(perform: onClick)
        .contextMenu { contextMenu }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Pastes into the active application")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Copy again", onCopyAgain)
        .accessibilityAction(named: item.isPinned ? "Unpin" : "Pin", onPin)
        .accessibilityAction(named: "Delete", onDelete)
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .top, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: item.type.symbolName)
                    .font(.system(size: 8, weight: .bold))
                Text(item.type.label)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(ClipyTheme.accent(for: item.type)))

            Text(Formatters.timeAgo(from: item.capturedAt))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(ClipyTheme.accent(for: item.type))
                    .accessibilityLabel("Pinned")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 11)
    }

    @ViewBuilder
    private var previewArea: some View {
        switch item.type {
        case .image:
            ImagePreview(item: item, thumbnail: thumbnail)
        case .url:
            URLPreview(item: item)
        case .files:
            FilesPreview(item: item, thumbnail: thumbnail)
        case .screenshot:
            ScreenshotPreview(item: item, thumbnail: thumbnail)
        default:
            TextPreview(item: item)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.displayTitle)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 11)
        .padding(.top, 6)
    }

    private var subtitle: String {
        switch item.type {
        case .text, .richText:
            if let c = item.characterCount { return Formatters.characterString(c) }
            return item.type.label
        case .url:
            return item.urlAbsoluteString ?? ""
        case .image:
            var parts: [String] = []
            if let w = item.imagePixelWidth, let h = item.imagePixelHeight { parts.append("\(w)×\(h)") }
            if let b = item.imageByteSize { parts.append(Formatters.byteString(b)) }
            return parts.joined(separator: " · ")
        case .files:
            return item.filesMissing ? "File missing" : (item.fileCount == 1 ? "1 file" : "\(item.fileCount) files")
        case .screenshot:
            if item.filesMissing { return "Capture missing" }
            if isRecording {
                var parts = ["Screen Recording"]
                if let b = item.imageByteSize { parts.append(Formatters.byteString(b)) }
                return parts.joined(separator: " · ")
            }
            var parts: [String] = []
            if let w = item.imagePixelWidth, let h = item.imagePixelHeight { parts.append("\(w)×\(h)") }
            if let b = item.imageByteSize { parts.append(Formatters.byteString(b)) }
            return parts.isEmpty ? "Screenshot" : parts.joined(separator: " · ")
        case .other:
            return "\(item.pasteboardTypeCount) representations"
        }
    }

    private var isRecording: Bool {
        item.fileNames.first.map { ClipboardContentType.isMovieName($0) } ?? false
    }

    // MARK: Styling

    private var cardBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: ClipyTheme.cardCorner, style: .continuous)
                .fill(ClipyTheme.cardBackground(colorScheme: colorScheme, isSelected: isSelected, isHovered: hovered))
            RoundedRectangle(cornerRadius: ClipyTheme.cardCorner, style: .continuous)
                .fill(ClipyTheme.tintedBackground(for: item.type, colorScheme: colorScheme))
        }
    }

    private var borderColor: Color {
        isSelected ? ClipyTheme.accent(for: item.type) : Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)
    }

    // MARK: Context menu & accessibility

    @ViewBuilder
    private var contextMenu: some View {
        Button("Copy Again") { onCopyAgain() }
        Button(item.isPinned ? "Unpin" : "Pin") { onPin() }
        Divider()
        Button("Delete", role: .destructive) { onDelete() }
    }

    private var accessibilityLabel: String {
        let time = Formatters.timeAgo(from: item.capturedAt)
        switch item.type {
        case .image:
            return "Image copied \(time)"
        case .url:
            return "Link \(item.displayTitle), copied \(time)"
        case .files:
            return "\(item.fileCount == 1 ? "File" : "\(item.fileCount) files"): \(item.fileNames.joined(separator: ", ")), copied \(time)"
        case .screenshot:
            return isRecording
                ? "Screen recording \(item.displayTitle), captured \(time)"
                : "Screenshot \(item.displayTitle), captured \(time)"
        case .text, .richText:
            let chars = item.characterCount.map { ", \($0) characters" } ?? ""
            return "Text copied \(time)\(chars)"
        case .other:
            return "Clipboard item copied \(time)"
        }
    }
}

// MARK: - Type-specific previews

private struct TextPreview: View {
    let item: ClipboardItem

    var body: some View {
        Group {
            if let preview = item.textPreview {
                Text(preview)
            } else {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 26))
                    .foregroundStyle(.tertiary)
            }
        }
        .font(.system(size: 11.5, design: .rounded))
        .foregroundStyle(item.textPreview == nil ? .tertiary : .secondary)
        .lineLimit(6)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

private struct ImagePreview: View {
    let item: ClipboardItem
    let thumbnail: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
            if let thumbnail {
                GeometryReader { geo in
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 26))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }
}

private struct URLPreview: View {
    let item: ClipboardItem

    private var host: String {
        guard let s = item.urlAbsoluteString, let u = URL(string: s) else { return "" }
        return u.host ?? s
    }

    private var path: String {
        guard let s = item.urlAbsoluteString, let u = URL(string: s) else { return "" }
        var p = u.path.isEmpty ? "/" : u.path
        if let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.query, !q.isEmpty {
            p += "?\(q)"
        }
        return p
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "globe")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(ClipyTheme.accent(for: .url).opacity(0.85))
                .padding(8)
                .background(
                    Circle().fill(ClipyTheme.accent(for: .url).opacity(0.14))
                )
            Text(host)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(path)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

/// Preview for Clipy-managed captures: Quick Look thumbnail of the single
/// referenced file; recordings get an explicit ▶ badge. No file-count badge
/// is shown — a capture always references exactly one file.
private struct ScreenshotPreview: View {
    let item: ClipboardItem
    let thumbnail: NSImage?

    private var isRecording: Bool {
        item.fileNames.first.map { ClipboardContentType.isMovieName($0) } ?? false
    }

    var body: some View {
        if let thumbnail, !item.filesMissing {
            thumbnailPreview
        } else {
            fallback
        }
    }

    private var thumbnailPreview: some View {
        ZStack(alignment: .center) {
            GeometryReader { geo in
                Image(nsImage: thumbnail!)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
            if isRecording {
                playBadge
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    private var playBadge: some View {
        Image(systemName: "play.circle.fill")
            .font(.system(size: 26))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.45), radius: 3)
            .accessibilityLabel("Screen recording")
    }

    /// Missing capture (deleted/renamed in Finder) — graceful, no crash.
    private var fallback: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: isRecording ? "film" : "camera.viewfinder")
                    .font(.system(size: 12))
                    .foregroundStyle(ClipyTheme.accent(for: .screenshot))
                    .frame(width: 16)
                Text(item.displayTitle)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            Text("Capture missing")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

private struct FilesPreview: View {
    let item: ClipboardItem
    let thumbnail: NSImage?

    var body: some View {
        if let thumbnail, !item.filesMissing {
            thumbnailPreview
        } else {
            nameList
        }
    }

    /// Quick Look–style preview of the first file; a badge keeps the
    /// multi-file nature visible.
    private var thumbnailPreview: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
            GeometryReader { geo in
                Image(nsImage: thumbnail!)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .padding(6)
            }
            if item.fileCount > 1 {
                Text("\(item.fileCount) files")
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.regularMaterial))
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    private var nameList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(displayedFiles, id: \.self) { name in
                HStack(spacing: 6) {
                    Image(systemName: icon(for: name))
                        .font(.system(size: 11))
                        .foregroundStyle(ClipyTheme.accent(for: .files))
                        .frame(width: 16)
                    Text(name)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                }
            }
            if item.fileCount > 3 {
                Text("+\(item.fileCount - 3) more")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var displayedFiles: [String] {
        Array(item.fileNames.prefix(3))
    }

    private func icon(for name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "pdf": return "doc.richtext"
        case "jpg", "jpeg", "png", "gif", "heic", "tiff": return "photo"
        case "mov", "mp4": return "film"
        case "mp3", "wav", "aac": return "music.note"
        case "zip", "tar", "gz": return "doc.zipper"
        case "swift", "py", "js", "ts", "c", "h", "cpp", "rb", "go": return "chevron.left.forwardslash.chevron.right"
        case "app": return "app"
        default: return "doc"
        }
    }
}
