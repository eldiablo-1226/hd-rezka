#if os(macOS)
import AppKit
import SwiftUI

/// improvement: the arrow of «Смотреть ▾», as tall as «Смотреть» beside it. SwiftUI's Menu keeps the Mac's fixed push
/// bezel (it stood 21 pt high beside the 48 pt button); AppKit's flexible push bezel takes the row's height and still
/// opens the system menu.
struct QualityPullDown: NSViewRepresentable {
    var qualities: [String]
    var pick: (String) -> Void

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.bezelStyle = .flexiblePush
        (button.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        button.imagePosition = .imageOnly
        let label = String(localized: "key_watch_in_quality")
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.pick = pick
        button.isEnabled = context.environment.isEnabled
        guard context.coordinator.qualities != qualities else { return }
        context.coordinator.qualities = qualities
        let menu = NSMenu()
        // A pull-down shows its first item on its face, not in the menu.
        let face = NSMenuItem()
        face.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        menu.addItem(face)
        for quality in qualities {
            let item = NSMenuItem(title: quality, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
            item.target = context.coordinator
            item.representedObject = quality
            menu.addItem(item)
        }
        button.menu = menu
    }

    /// The row's height when the row gives one (the bezel stretches), the control's own otherwise.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 44, height: proposal.height ?? nsView.intrinsicContentSize.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(pick: pick) }

    final class Coordinator: NSObject {
        var pick: (String) -> Void
        var qualities: [String] = []

        init(pick: @escaping (String) -> Void) { self.pick = pick }

        /// The item, or the pop-up button that sends for it.
        @objc func choose(_ sender: Any?) {
            let item = (sender as? NSMenuItem) ?? (sender as? NSPopUpButton)?.selectedItem
            if let quality = item?.representedObject as? String { pick(quality) }
        }
    }
}
#endif
