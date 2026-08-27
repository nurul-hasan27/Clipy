import Foundation
import CoreGraphics

/// Pure popup-positioning math (AppKit global screen coordinates, bottom-left origin).
///
/// Placement policy:
///   1. Horizontally centered on the pointer.
///   2. Vertically: prefer the panel *below* the pointer (like a context menu);
///      if it does not fit below, place it *above*; if it fits nowhere, center
///      it in the work area.
///   3. The result is always clamped fully inside the target screen's visible
///      frame (menu bar and Dock respected via `visibleFrame`).
///
/// Coordinates are global; passing a different screen's `visibleFrame` makes
/// the same math correct for any display in any arrangement.
enum PanelPositioning {

    static let defaultCursorGap: CGFloat = 16
    static let defaultScreenMargin: CGFloat = 12

    /// Returns the panel origin (bottom-left) that anchors the panel to `mouse`
    /// while keeping it fully inside `visibleFrame`.
    static func origin(mouse: CGPoint,
                       visibleFrame: CGRect,
                       panelSize: CGSize,
                       cursorGap: CGFloat = defaultCursorGap,
                       screenMargin: CGFloat = defaultScreenMargin) -> CGPoint {
        precondition(panelSize.width > 0 && panelSize.height > 0, "panel size must be positive")

        // --- Horizontal: center on the pointer, clamp into the frame.
        var x = mouse.x - panelSize.width / 2
        let maxX = visibleFrame.maxX - screenMargin - panelSize.width
        if maxX < visibleFrame.minX + screenMargin {
            // Panel is wider than the usable frame: center it.
            x = visibleFrame.midX - panelSize.width / 2
        } else {
            x = min(max(x, visibleFrame.minX + screenMargin), maxX)
        }

        // --- Vertical: below the pointer, else above, else vertically centered.
        let belowOrigin = mouse.y - cursorGap - panelSize.height       // top edge sits `gap` under the pointer
        let aboveOrigin = mouse.y + cursorGap                          // bottom edge sits `gap` over the pointer
        var y: CGFloat
        if belowOrigin >= visibleFrame.minY + screenMargin {
            y = belowOrigin
        } else if aboveOrigin + panelSize.height <= visibleFrame.maxY - screenMargin {
            y = aboveOrigin
        } else {
            y = visibleFrame.minY + (visibleFrame.height - panelSize.height) / 2
        }
        y = min(max(y, visibleFrame.minY + screenMargin),
                visibleFrame.maxY - screenMargin - panelSize.height)

        return CGPoint(x: x, y: y)
    }

    /// The panel frame for a given mouse location, guaranteed inside `visibleFrame`.
    static func frame(mouse: CGPoint,
                      visibleFrame: CGRect,
                      panelSize: CGSize,
                      cursorGap: CGFloat = defaultCursorGap,
                      screenMargin: CGFloat = defaultScreenMargin) -> CGRect {
        let o = origin(mouse: mouse, visibleFrame: visibleFrame, panelSize: panelSize,
                       cursorGap: cursorGap, screenMargin: screenMargin)
        return CGRect(origin: o, size: panelSize)
    }
}
