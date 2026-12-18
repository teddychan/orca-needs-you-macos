import AppKit
import NeedsYouCore

/// Draws the menu bar bell for each state.
///
/// | State | Bell | Colour | Inside |
/// |---|---|---|---|
/// | quiet | outline | menu bar colour | empty |
/// | ringing | ringing | orange, or menu bar colour with the setting off | count, 1 to 9, then 9+ |
/// | warning | ringing | yellow | count from reachable Macs |
/// | missing | crossed out | grey | empty |
@MainActor
enum BellImage {
    private static let pointSize: CGFloat = 15

    static func image(for bell: BellState, orange: Bool) -> NSImage {
        switch bell {
        case .quiet:
            return symbol("bell", color: nil, badge: nil)
        case .ringing(let count):
            return symbol("bell.and.waves.left.and.right",
                          color: orange ? .systemOrange : nil,
                          badge: BellState.badge(for: count))
        case .warning(let count):
            return symbol("bell.and.waves.left.and.right",
                          color: .systemYellow,
                          badge: BellState.badge(for: count))
        case .missing:
            return symbol("bell.slash", color: .systemGray, badge: nil)
        }
    }

    /// A nil colour draws a template image, which macOS tints like the rest of the menu bar.
    private static func symbol(_ name: String, color: NSColor?, badge: String?) -> NSImage {
        var configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        if let color {
            configuration = configuration.applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        }
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else {
            return NSImage()
        }
        guard let badge else {
            base.isTemplate = color == nil
            return base
        }

        let size = base.size
        // Read-only inside the drawing handler, which AppKit may call off the main thread.
        nonisolated(unsafe) let symbolImage = base
        nonisolated(unsafe) let ink = color ?? .black
        let image = NSImage(size: size, flipped: false) { rect in
            symbolImage.draw(in: rect)
            let font = NSFont.systemFont(ofSize: badge.count > 1 ? 6.5 : 7.5, weight: .heavy)
            let text = NSAttributedString(string: badge, attributes: [
                .font: font,
                .foregroundColor: ink,
            ])
            let textSize = text.size()
            // The bell's body sits a little above the middle of the symbol, over the clapper.
            let origin = NSPoint(
                x: rect.midX - textSize.width / 2,
                y: rect.minY + rect.height * 0.56 - textSize.height / 2
            )
            text.draw(at: origin)
            return true
        }
        image.isTemplate = color == nil
        return image
    }
}
