import SwiftUI

/// Visual identity for clipboard cards — original design language:
/// soft tinted cards, colored type badges, quiet typography.
enum ClipyTheme {
    static let cardCorner: CGFloat = 16
    static let panelCorner: CGFloat = 20

    static func accent(for type: ClipboardContentType) -> Color {
        switch type {
        case .text: return Color(red: 0.95, green: 0.62, blue: 0.20)   // amber
        case .richText: return Color(red: 0.62, green: 0.51, blue: 0.94) // violet
        case .url: return Color(red: 0.23, green: 0.56, blue: 0.96)    // blue
        case .image: return Color(red: 0.94, green: 0.36, blue: 0.42)  // coral
        case .files: return Color(red: 0.16, green: 0.68, blue: 0.47)  // green
        case .screenshot: return Color(red: 0.02, green: 0.71, blue: 0.83) // teal — distinct from every other tag
        case .other: return Color(red: 0.55, green: 0.57, blue: 0.60)  // gray
        }
    }

    static func tintedBackground(for type: ClipboardContentType, colorScheme: ColorScheme) -> Color {
        let base = accent(for: type)
        return colorScheme == .dark
            ? base.opacity(0.16)
            : base.opacity(0.10)
    }

    static func cardBackground(colorScheme: ColorScheme, isSelected: Bool, isHovered: Bool) -> Color {
        colorScheme == .dark
            ? Color(white: isHovered ? 0.24 : 0.21)
            : Color(white: isHovered ? 0.97 : 0.99)
    }
}
