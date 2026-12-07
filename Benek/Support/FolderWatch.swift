import Foundation

/// Opens a folder for event watching.
///
/// On first access to folders such as Downloads, Desktop and Documents, macOS asks for permission and `open` does not return until
/// it is answered. If called on the main thread, the app freezes for that time; so
/// the open work is done in the background and the result is reported on the main thread.
nonisolated enum FolderWatch {
    /// `then` is called with the file descriptor; if it couldn't be opened (permission denied, folder missing), the value is negative.
    /// Closing the descriptor is up to the caller.
    static func open(_ url: URL, then: @escaping @MainActor @Sendable (Int32) -> Void) {
        let path = url.path
        DispatchQueue.global(qos: .utility).async {
            let descriptor = Darwin.open(path, O_EVTONLY)
            DispatchQueue.main.async { then(descriptor) }
        }
    }
}

/// Watchers that make macOS ask for permission at startup: downloads and screenshots (folder
/// access), Bluetooth connections. They are not started before onboarding finishes; otherwise the user meets permission prompts before
/// even reading what the app is.
enum PromptingMonitors {
    /// Starts the watchers of enabled activities; calling it again is harmless.
    /// No permission is ever asked for a disabled activity.
    static func startEnabled() {
        let settings = AppSettings.shared
        if settings.downloadActivity { DownloadMonitor.shared.start() }
        if settings.screenshotActivity { ScreenshotMonitor.shared.start() }
        if settings.bluetoothAlerts { BluetoothMonitor.shared.start() }
    }
}
