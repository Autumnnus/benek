import SwiftUI

@main
enum Main {
    static func main() {
        // Settings and data left under the old name (DynamicIsland) are migrated before anything else is read.
        LegacyMigration.runIfNeeded()
        BenekApp.main()
    }
}

struct BenekApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var settings = AppSettings.shared
    @State private var updates = UpdateChecker.shared

    init() {
        // Package preview invoked by an AI agent: runs and exits without connecting to the window server.
        PetAgentPack.runCommandLineIfRequested()
        // MCP server launched by Claude Code / Codex / Antigravity: forwards requests to the running app.
        AgentControlMCP.runIfRequested()
    }

    var body: some Scene {
        MenuBarExtra("Benek", systemImage: "capsule.inset.filled", isInserted: $settings.showMenuBarIcon) {
            Button("Open Notch") {
                NotchManager.shared.controllers.values.first?.viewModel.open()
            }
            Button("Settings…") {
                SettingsWindowController.shared.show()
            }
            .keyboardShortcut(",")
            Button("Welcome Tour and Setup…") {
                OnboardingWindowController.shared.show()
            }
            if updates.availableVersion != nil {
                Button("Download Update…") {
                    updates.openDownloadPage()
                }
            }
            Divider()
            Button("Quit Benek") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
