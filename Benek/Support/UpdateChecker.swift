import AppKit
import Observation
import OSLog
import SwiftUI

/// Checks the latest release on GitHub once a day; if there is a newer one, announces it in the notch. Does not download or
/// install anything: "Download" opens the release page. Those who installed with Homebrew update with `brew upgrade`.
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    enum State: Equatable { case idle, checking, upToDate, available(String), failed }
    private(set) var state: State = .idle

    @ObservationIgnored private var timer: Timer?
    private nonisolated static let log = Logger(subsystem: AppIdentity.subsystem, category: "update")
    private static let interval: TimeInterval = 24 * 3600
    private static let lastCheckedKey = "updateLastChecked"
    /// Each release is announced in the notch only once; afterwards it stays in Settings and the menu bar.
    private static let announcedKey = "updateAnnounced"

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    var availableVersion: String? { if case .available(let version) = state { version } else { nil } }

    func start() {
        guard timer == nil, !PreviewRenderer.isRendering else { return }
        // Waits a bit so it does not slow down launch; then checks hourly "is it time yet".
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { UpdateChecker.shared.checkIfDue() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self.checkIfDue() }
    }

    private func checkIfDue() {
        guard AppSettings.shared.checkForUpdates else { return }
        if let last = UserDefaults.standard.object(forKey: Self.lastCheckedKey) as? Date,
           Date.now.timeIntervalSince(last) < Self.interval { return }
        check(announce: true)
    }

    /// `announce`: if there is a newer one, show it in the notch. If the user pressed "Check Now", the result is already visible in Settings.
    func check(announce: Bool) {
        guard state != .checking else { return }
        state = .checking
        Task {
            let latest = await Self.fetchLatest()
            UserDefaults.standard.set(Date.now, forKey: Self.lastCheckedKey)
            guard let latest else {
                state = .failed
                return
            }
            guard Self.isNewer(latest, than: current) else {
                state = .upToDate
                return
            }
            state = .available(latest)
            if announce, UserDefaults.standard.string(forKey: Self.announcedKey) != latest {
                UserDefaults.standard.set(latest, forKey: Self.announcedKey)
                LiveActivityCenter.shared.show(.update, for: 12)
            }
        }
    }

    func openDownloadPage() {
        NSWorkspace.shared.open(AppLinks.releases)
    }

    private nonisolated static func fetchLatest() async -> String? {
        var request = URLRequest(url: AppLinks.latestRelease, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else {
            log.info("could not read latest version")
            return nil
        }
        return tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    }

    /// "1.10" > "1.9", "1.2.1" > "1.2"; suffixes such as a trailing "-beta" are not counted.
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ version: String) -> [Int] {
            version.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for index in 0..<max(a.count, b.count) {
            let left = index < a.count ? a[index] : 0, right = index < b.count ? b[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    func loadPreview() {
        state = .available("1.1")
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

/// Line below it: what it is and Download.
struct UpdateBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("A new version of Benek is available")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            PillButton(title: String(localized: "update.download", defaultValue: "Download"), tint: .white.opacity(0.12), text: .white, symbol: "arrow.down") {
                UpdateChecker.shared.openDownloadPage()
                LiveActivityCenter.shared.dismissTransient()
            }
        }
        .padding(.bottom, 4)
    }
}
