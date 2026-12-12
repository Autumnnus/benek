import AppKit
import Observation
import OSLog
@preconcurrency import Sparkle
import SwiftUI

/// Updates through Sparkle. Sparkle checks the feed attached to the latest GitHub release once a day, downloads a newer
/// version in the background and verifies its signature; the notch then offers it, and one click installs it and restarts
/// Benek. If Benek quits first, the update is installed on the way out. When the download can't happen in the background
/// (e.g. the app sits in a folder that needs an administrator password), "Update" opens Sparkle's own window instead.
/// Those who installed with Homebrew get the same updates; the cask is marked `auto_updates`.
@Observable
final class UpdateChecker: NSObject {
    static let shared = UpdateChecker()

    enum State: Equatable {
        case idle, checking, upToDate, failed
        /// Found; being downloaded, or waiting for the user in Sparkle's window.
        case available(String)
        /// Downloaded and verified; one click installs it.
        case ready(String)
    }
    private(set) var state: State = .idle

    @ObservationIgnored private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    /// Sparkle's "install now and relaunch" for a downloaded update.
    @ObservationIgnored private var installNow: (() -> Void)?
    private nonisolated static let log = Logger(subsystem: AppIdentity.subsystem, category: "update")
    /// Each release is announced in the notch only once; afterwards it stays in Settings and the menu bar.
    private static let announcedKey = "updateAnnounced"

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    var availableVersion: String? {
        switch state {
        case .available(let version), .ready(let version): version
        default: nil
        }
    }

    func start() {
        guard !PreviewRenderer.isRendering else { return }
        applySettings()
        do { try controller.updater.start() } catch { Self.log.error("updater did not start: \(error.localizedDescription, privacy: .public)") }
    }

    /// The "Check for updates automatically" setting drives Sparkle's daily check.
    func applySettings() {
        guard !PreviewRenderer.isRendering else { return }
        controller.updater.automaticallyChecksForUpdates = AppSettings.shared.checkForUpdates
    }

    /// "Check Now": quiet check whose result shows in Settings; a newer version starts downloading right away.
    func checkNow() {
        guard controller.updater.canCheckForUpdates, state != .checking else { return }
        state = .checking
        controller.updater.checkForUpdatesInBackground()
    }

    /// "Update": installs and restarts if the download is ready, otherwise shows Sparkle's window for this update.
    func install() {
        if let installNow {
            installNow()
        } else {
            NSApp.activate()
            controller.updater.checkForUpdates()
        }
    }

    private func announce(_ version: String) {
        guard UserDefaults.standard.string(forKey: Self.announcedKey) != version else { return }
        UserDefaults.standard.set(version, forKey: Self.announcedKey)
        LiveActivityCenter.shared.show(.update, for: 12)
    }

    func loadPreview() {
        state = .ready("1.1")
    }
}

extension UpdateChecker: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        if case .ready = state { return }
        state = .available(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        state = .upToDate
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let code = (error as NSError).code
        if code == Int(SUError.noUpdateError.rawValue) { state = .upToDate; return }
        Self.log.info("update check stopped: \(error.localizedDescription, privacy: .public)")
        if state == .checking { state = .failed }
    }

    /// Downloaded in the background. Returning true: Benek offers it in the notch instead of Sparkle's reminder.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        installNow = immediateInstallHandler
        state = .ready(item.displayVersionString)
        announce(item.displayVersionString)
        return true
    }
}

extension UpdateChecker: @preconcurrency SPUStandardUserDriverDelegate {
    /// Benek is a menu bar app: an update found by the daily check is announced in the notch, not with a window popping up.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate else { return }
        if case .ready = self.state { return }
        self.state = .available(update.displayVersionString)
        announce(update.displayVersionString)
    }
}

// MARK: - Closed notch

struct UpdateLeading: View {
    var body: some View {
        Image(systemName: "arrow.down.circle.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.green)
    }
}

struct UpdateTrailing: View {
    @State private var updates = UpdateChecker.shared

    var body: some View {
        Text(verbatim: updates.availableVersion ?? "")
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
    }
}

/// Line below it: what it is and Update.
struct UpdateBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("A new version of Benek is available")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            PillButton(title: String(localized: "update.install", defaultValue: "Update"), tint: .white.opacity(0.12), text: .white, symbol: "arrow.down") {
                UpdateChecker.shared.install()
                LiveActivityCenter.shared.dismissTransient()
            }
        }
        .padding(.bottom, 4)
    }
}
