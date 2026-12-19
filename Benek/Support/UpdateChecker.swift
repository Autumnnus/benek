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
        /// Found, but Sparkle could not download it on its own: "Update" opens Sparkle's window for it.
        case available(String)
        /// Being downloaded in the background; Sparkle reports no progress for these, so it is shown as busy.
        case downloading(String)
        /// Downloaded and verified; one click installs it.
        case ready(String)
        /// "Update" was clicked: Benek is about to quit, be replaced and start again.
        case installing(String)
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
    /// The newer version, whatever stage it is at.
    var newVersion: String? {
        switch state {
        case .available(let version), .downloading(let version), .ready(let version), .installing(let version): version
        default: nil
        }
    }
    /// The version "Update" acts on right now (nil while it is still downloading or already installing).
    var availableVersion: String? {
        switch state {
        case .available(let version), .ready(let version): version
        default: nil
        }
    }
    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: true
        default: false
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
        guard !isBusy else { return }
        guard controller.updater.canCheckForUpdates else {
            // A background check or download is already running; its result arrives through the delegate.
            Self.log.info("check skipped: an update session is already running")
            return
        }
        state = .checking
        controller.updater.checkForUpdatesInBackground()
    }

    /// "Update": installs and restarts if the download is ready, otherwise shows Sparkle's window for this update.
    func install() {
        if let installNow, case .ready(let version) = state {
            Self.log.info("installing \(version, privacy: .public) now")
            state = .installing(version)
            self.installNow = nil
            installNow()
            // Sparkle's helper asks Benek to quit with a quit event, which does not always arrive (it was lost while the
            // Settings window was in front). The installer is already told to install and relaunch, so quitting ourselves
            // lets it continue.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, case .installing = self.state else { return }
                Self.log.info("quitting so the installer can replace Benek")
                NSApp.terminate(nil)
            }
            // If Benek is still here after this, quitting was cancelled. The update is still installed when Benek quits.
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                guard let self, case .installing = self.state else { return }
                Self.log.error("install did not start; the update will be installed when Benek quits")
                self.state = .failed
            }
        } else if case .available = state {
            NSApp.activate()
            controller.updater.checkForUpdates()
        } else {
            Self.log.info("update clicked while \(String(describing: self.state), privacy: .public); nothing to do yet")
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
        switch state {
        case .ready, .installing: return
        default: state = .available(item.displayVersionString)
        }
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        state = .downloading(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        state = .upToDate
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let code = (error as NSError).code
        if code == Int(SUError.noUpdateError.rawValue) { state = .upToDate; return }
        Self.log.info("update check stopped: \(error.localizedDescription, privacy: .public)")
        switch state {
        case .checking, .downloading: state = .failed
        default: break
        }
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
        switch self.state {
        case .ready, .installing: return
        default: break
        }
        self.state = .available(update.displayVersionString)
        announce(update.displayVersionString)
    }
}

// MARK: - Closed notch

struct UpdateLeading: View {
    @State private var updates = UpdateChecker.shared

    var body: some View {
        // After an update has been installed, the same activity says so and links to What's New.
        let justUpdated = updates.newVersion == nil && Changelog.updatedTo != nil
        Image(systemName: justUpdated ? "sparkles" : "arrow.down.circle.fill")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(justUpdated ? .yellow : .green)
    }
}

struct UpdateTrailing: View {
    @State private var updates = UpdateChecker.shared

    var body: some View {
        Text(verbatim: updates.newVersion ?? Changelog.updatedTo ?? "")
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
    }
}

/// Line below it: what it is and Update.
struct UpdateBanner: View {
    @State private var updates = UpdateChecker.shared

    var body: some View {
        if updates.newVersion == nil, Changelog.updatedTo != nil {
            UpdatedBanner()
        } else {
            AvailableBanner()
        }
    }
}

/// Shown once after an update: Benek was updated, with a link to its notes.
private struct UpdatedBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Benek was updated")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            PillButton(title: String(localized: "What’s New"), tint: .white.opacity(0.12), text: .white, symbol: "sparkles") {
                Changelog.showInSettings()
            }
        }
        .padding(.bottom, 4)
    }
}

private struct AvailableBanner: View {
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
