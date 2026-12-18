import AppKit
import NeedsYouCore

/// Opens an item in Orca: its chat on the Mac it lives on, then Orca brought forward. It only
/// opens; nothing is answered or changed.
@MainActor
struct OrcaOpener {
    let runner: any CommandRunner
    let locator: OrcaToolLocator

    func open(_ item: NeedsYouItem) {
        let plan = OpenPlan.plan(for: item)
        Task {
            if let arguments = plan.arguments {
                _ = try? await runner.run(arguments, timeout: .seconds(15))
            }
            if plan.activatesOrca { activateOrca() }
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
