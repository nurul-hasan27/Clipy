import SwiftUI

/// What a tile shows beyond the item's own metadata, loaded as it's needed.
struct ClipLook {
    var kind: ClipKind
    var rich: RichText?
    var picture: ClipPicture?
}

/// A thumbnail, and whether its top and bottom are bright enough for dark lettering.
struct ClipPicture {
    let image: NSImage
    let isLight: Bool
    let isBaseLight: Bool

    init(_ image: NSImage) {
        self.image = image
        isLight = Self.isLight(image, rows: 0..<4)
        isBaseLight = Self.isLight(image, rows: 13..<16)
    }

    /// Samples a strip behind lettering (rows of 16, from the top), cropped the
    /// way the tile crops.
    private static func isLight(_ image: NSImage, rows: Range<Int>) -> Bool {
        let side = 16
        guard image.size.width > 0, image.size.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return true }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let target = CGFloat(side)
        let scale = max(target / image.size.width, target / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(x: (target - size.width) / 2, y: (target - size.height) / 2, width: size.width, height: size.height))
        context.flushGraphics()
        var levels: [Double] = []
        for y in rows {
            for x in 0..<side {
                guard let c = rep.colorAt(x: x, y: y) else { continue }
                let level = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
                levels.append(level * c.alphaComponent + (1 - c.alphaComponent))
            }
        }
        guard !levels.isEmpty else { return true }
        levels.sort()
        return levels.reduce(0, +) / Double(levels.count) > 0.6 && levels[levels.count / 6] > 0.42
    }
}

/// One clip on a glass tile. Clicking it pastes; the selected or hovered tile
/// swaps its caption for Paste, Pin and Delete.
struct ClipboardCardView: View {
    let item: ClipboardItem
    let isSelected: Bool
    let isHovered: Bool
    /// The pointer is on a different tile, which then has the buttons.
    let isAnotherHovered: Bool
    let look: ClipLook
    let onClick: () -> Void
    let onCopyAgain: () -> Void
    let onCopyText: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    let onHover: (Bool) -> Void

    static let height: CGFloat = 164
    private static let corner: CGFloat = 18

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var palette: Palette { colorScheme.palette }

    /// Pictures and colours fill the whole tile; everything else sits on it.
    private var picture: ClipPicture? {
        item.type == .image || item.type == .screenshot ? (item.filesMissing ? nil : look.picture) : nil
    }
    private var color: ClipColor? { look.kind == .color ? ClipColor(item.textPreview) : nil }

    /// Lettering that reads on whatever fills the tile.
    private var ink: Color {
        guard let isLight = picture?.isLight ?? color?.isLight else { return palette.ink }
        return isLight ? .hex(0x1D1D1F) : .white
    }
    /// The same, for the row along the bottom.
    private var baseInk: Color {
        guard let isLight = picture?.isBaseLight ?? color?.isLight else { return palette.ink }
        return isLight ? .hex(0x1D1D1F) : .white
    }
    private var faint: Color { picture == nil && color == nil ? palette.secondary : ink }

    var body: some View {
        VStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 9) {
                header
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            bottomRow.frame(height: 26)
        }
        .padding(EdgeInsets(top: 9, leading: 11, bottom: 10, trailing: 11))
        .frame(height: Self.height)
        .foregroundStyle(ink)
        .background { fill }
        .background(ClipTileBackground(radius: Self.corner, tint: look.kind.tint, isSelected: isSelected, ring: .gold))
        .offset(y: isHovered && !reduceMotion ? -2 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isHovered)
        // Hover is purely visual — it must never drive selection or scrolling.
        .onHover(perform: onHover)
        .contentShape(RoundedRectangle(cornerRadius: Self.corner, style: .circular))
        .onTapGesture(perform: onClick)
        .contextMenu {
            Button("Copy Again", action: onCopyAgain)
            if hasWords { Button("Copy Text from Picture", action: onCopyText) }
            Button(item.isPinned ? "Unpin" : "Pin", action: onPin)
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
        .help(details)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(Edition.pastes ? "Pastes into the active application" : "Copies it, ready to paste")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, onClick)
        .accessibilityAction(named: "Copy again", onCopyAgain)
        .accessibilityActions { if hasWords { Button("Copy text from picture", action: onCopyText) } }
        .accessibilityAction(named: item.isPinned ? "Unpin" : "Pin", onPin)
        .accessibilityAction(named: "Delete", onDelete)
    }

    // MARK: Header, footer & actions

    private var header: some View {
        HStack(spacing: 7) {
            KindBadge(kind: look.kind)
            Text(isRecording ? "Recording" : look.kind.title)
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(Formatters.shortAge(from: item.capturedAt))
                .font(.system(size: 12))
                .foregroundStyle(faint)
        }
        .lineLimit(1)
        .frame(height: 20)
    }

    /// At rest: where the clip came from, and a filled pin if it's pinned.
    /// Selected or hovered: Paste, Pin and Delete; the selected one also names
    /// its key. Everything keeps its place, so nothing shifts between states.
    private var bottomRow: some View {
        let isActive = isHovered || (isSelected && !isAnotherHovered)
        return ZStack(alignment: .bottomLeading) {
            Text(picture == nil ? item.sourceAppName ?? "" : "")
                .font(.system(size: 12))
                .foregroundStyle(faint)
                .lineLimit(1)
                .frame(maxWidth: 108, alignment: .leading)
                .padding(.leading, 1)
                .opacity(isHovered || isSelected ? 0 : 1)
            HStack(spacing: 0) {
                Button(Edition.pastes ? "Paste" : "Copy", action: onClick)
                    .buttonStyle(PasteButtonStyle(onPicture: picture != nil || color != nil))
                    .shown(isActive)
                    .padding(.trailing, 7)
                HStack(spacing: 4) {
                    Text("press").font(.system(size: 11)).fixedSize()
                    Glyph(art: .returnKey, size: 9)
                }
                .opacity(isSelected && !hasWords ? 0.82 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                if hasWords {
                    Button(action: onCopyText) { Glyph(art: .words, size: 14) }
                        .buttonStyle(MiniButtonStyle())
                        .shown(isActive)
                        .help("Copy the words in this picture")
                }
                Button(action: onPin) { Glyph(art: item.isPinned ? .pinned : .pin, size: 13) }
                    .buttonStyle(MiniButtonStyle(isLit: item.isPinned))
                    .shown(isActive || item.isPinned)
                    .help(item.isPinned ? "Pinned. Click to unpin" : "Pin to keep this clip")
                Button(action: onDelete) { Glyph(art: .trash, size: 13) }
                    .buttonStyle(MiniButtonStyle())
                    .shown(isActive)
                    .help("Delete")
            }
            .frame(height: 22)
        }
        .foregroundStyle(baseInk)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .animation(.easeOut(duration: 0.16), value: isActive)
    }

    // MARK: Content

    @ViewBuilder
    private var fill: some View {
        if let picture {
            Color.clear
                .overlay(Image(nsImage: picture.image).resizable().scaledToFill())
                .overlay(alignment: .top) {
                    if !picture.isLight { // shade behind the header
                        LinearGradient(stops: [
                            .init(color: .hex(0x0E1222, 0.62), location: 0), .init(color: .hex(0x0E1222, 0.5), location: 0.26),
                            .init(color: .hex(0x0E1222, 0.2), location: 0.62), .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.height * 0.62)
                    }
                }
                .overlay {
                    if isRecording {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.45), radius: 3)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .circular))
        } else if let color {
            RoundedRectangle(cornerRadius: Self.corner, style: .circular)
                .fill(Color(.sRGB, red: color.red, green: color.green, blue: color.blue))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch look.kind {
        case .image, .screenshot:
            if picture == nil { missingPicture }
        case .link:
            link
        case .file:
            file
        case .color:
            Text(preview).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 1)
                .padding(.top, 5)
        case .code:
            Text(preview).font(.system(size: 13, design: .monospaced)).lineSpacing(3).lineLimit(4)
                .padding(.horizontal, 1)
        case .rich:
            Text(formatted).lineSpacing(3).lineLimit(4)
                .padding(.horizontal, 1)
        case .text:
            Text(preview).font(.system(size: 14)).lineSpacing(3).lineLimit(4)
                .padding(.horizontal, 1)
        }
    }

    private var preview: String {
        item.textPreview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? item.type.label
    }

    private var formatted: AttributedString {
        var result = AttributedString()
        for run in look.rich?.runs ?? [] {
            var text = AttributedString(run.text)
            var font = Font.system(size: run.style.contains(.heading) ? 15 : 14,
                                   weight: run.style.isDisjoint(with: [.heading, .bold]) ? .regular : .semibold)
            if run.style.contains(.code) { font = font.monospaced() }
            if run.style.contains(.italic) { font = font.italic() }
            text.font = font
            if run.style.contains(.underline) { text.underlineStyle = .single }
            if run.style.contains(.link) { text.foregroundColor = colorScheme == .dark ? .hex(0x6CB2FF) : palette.accent }
            if run.style.contains(.highlight) { text.backgroundColor = .hex(0xFF9628, 0.42) }
            result += text
        }
        return result
    }

    private var link: some View {
        let url = item.urlAbsoluteString.flatMap { URLComponents(string: $0) }
        var path = url?.path ?? ""
        if let query = url?.query, !query.isEmpty { path += "?\(query)" }
        return VStack(alignment: .leading, spacing: 1) {
            Text(url?.host ?? item.displayTitle)
                .font(.system(size: 14, weight: .semibold))
            Text(path.isEmpty ? "/" : path)
                .font(.system(size: 13))
                .foregroundStyle(palette.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 1)
    }

    private var file: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                if let image = look.picture?.image, !item.filesMissing {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 96, maxHeight: 48, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .circular))
                        .shadow(color: .hex(0x141E3C, 0.16), radius: 3, y: 2)
                } else {
                    sheet
                }
                if item.fileCount > 1 {
                    Text("\(item.fileCount) files")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(palette.button))
                }
                if item.filesMissing {
                    Text("Missing").font(.system(size: 12)).foregroundStyle(palette.secondary)
                }
            }
            Spacer(minLength: 2)
            Text(item.fileCount > 1 ? item.fileNames.joined(separator: ", ") : item.displayTitle)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 1)
    }

    /// A paper sheet with the file's extension.
    private var sheet: some View {
        let ext = ((item.fileNames.first ?? "") as NSString).pathExtension.uppercased()
        return Text(ext.isEmpty ? "FILE" : String(ext.prefix(4)))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.hex(0x1D1D1F))
            .padding(.bottom, 6)
            .frame(width: 38, height: 48, alignment: .bottom)
            .background(SheetShape()
                .fill(LinearGradient(colors: [.white, .hex(0xEDF1F7)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .hex(0x141E3C, 0.16), radius: 3, y: 2))
    }

    /// The capture was moved or deleted, or its thumbnail is not ready yet.
    private var missingPicture: some View {
        VStack(spacing: 6) {
            Image(systemName: isRecording ? "film" : "photo").font(.system(size: 24))
            if item.filesMissing { Text("Capture missing").font(.system(size: 13)) }
        }
        .foregroundStyle(palette.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hasWords: Bool { item.pictureText?.isEmpty == false }

    private var isRecording: Bool {
        item.type == .screenshot && (item.fileNames.first.map { ClipboardContentType.isMovieName($0) } ?? false)
    }

    // MARK: Descriptions

    /// Tooltip: what the clip is, and its size.
    private var details: String {
        var parts = [isRecording ? "Screen Recording" : look.kind.title]
        switch item.type {
        case .text, .richText:
            if let count = item.characterCount { parts.append(Formatters.characterString(count)) }
        case .url:
            parts = [item.urlAbsoluteString ?? item.type.label]
        case .image, .screenshot:
            if item.type == .screenshot { parts.append(item.displayTitle) }
            if let w = item.imagePixelWidth, let h = item.imagePixelHeight { parts.append("\(w) × \(h)") }
            if let bytes = item.imageByteSize { parts.append(Formatters.byteString(bytes)) }
        case .files:
            parts = [item.fileNames.joined(separator: "\n")]
        case .other:
            parts.append("\(item.pasteboardTypeCount) representations")
        }
        return parts.joined(separator: " · ")
    }

    private var accessibilityLabel: String { (item.isPinned ? "Pinned. " : "") + description }

    private var description: String {
        let time = Formatters.timeAgo(from: item.capturedAt)
        switch item.type {
        case .image:
            return "Image copied \(time)"
        case .url:
            return "Link \(item.displayTitle), copied \(time)"
        case .files:
            return "\(item.fileCount == 1 ? "File" : "\(item.fileCount) files"): \(item.fileNames.joined(separator: ", ")), copied \(time)"
        case .screenshot:
            return "\(isRecording ? "Screen recording" : "Screenshot") \(item.displayTitle), captured \(time)"
        case .text, .richText:
            return "\(look.kind.title): \(item.textPreview?.prefix(120) ?? ""), copied \(time)"
        case .other:
            return "Clipboard item copied \(time)"
        }
    }
}

private extension View {
    /// Fades in place, and can't be clicked while hidden.
    func shown(_ isShown: Bool) -> some View { opacity(isShown ? 1 : 0).allowsHitTesting(isShown) }
}

/// The quiet Paste pill.
private struct PasteButtonStyle: ButtonStyle {
    let onPicture: Bool
    @State private var hovered = false
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let palette = colorScheme.palette
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(onPicture ? .hex(0x1D1D1F) : palette.ink)
            .fixedSize()
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(Capsule().fill(onPicture ? .white.opacity(0.82) : hovered ? palette.pillHover : palette.pill))
            .overlay { if !onPicture { Capsule().strokeBorder(palette.pillLine, lineWidth: 0.5).padding(-0.5) } }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { hovered = $0 }
    }
}

/// A bare icon that lights up under the pointer.
private struct MiniButtonStyle: ButtonStyle {
    var isLit = false
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isLit || hovered ? 1 : 0.72)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Color.hex(0x8088A0, hovered ? 0.22 : 0)))
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .onHover { hovered = $0 }
    }
}

/// Page outline with one large rounded corner.
private struct SheetShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: 5)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: 14)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: 5)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: 5)
        p.closeSubpath()
        return p
    }
}
