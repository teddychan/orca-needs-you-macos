import AppKit
import NeedsYouCore

/// Opens an item in Orca: its chat on the Mac it lives on, then this Mac's Orca brought
/// forward when the chat is here. Anything else comes back as a message for the menu. It only
/// opens; nothing is answered or changed.
@MainActor
struct OrcaOpener {
    let opener: ItemOpener
    let locator: OrcaToolLocator
    /// Called with the message to show in the menu, when the outcome needs one.
    let onMessage: (String) -> Void

    func open(_ item: NeedsYouItem) {
        Task {
            let outcome = await opener.open(item)
            if outcome.bringsOrcaForward { activateOrca() }
            if outcome.needsMessage { onMessage(Format.openMessage(outcome, item: item)) }
        }
    }

    /// The Orca app is the bundle the command-line tool lives in.
    private func activateOrca() {
        guard let tool = locator.locate(),
              let range = tool.range(of: ".app/") else { return }
        let appURL = URL(fileURLWithPath: String(tool[..<range.lowerBound]) + ".app")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, _ in }
    }
}
