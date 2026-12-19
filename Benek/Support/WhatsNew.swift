import AppKit
import SwiftUI

/// Release notes. The lines come from CHANGELOG.md through the generated Changelog.swift, so they are translated like
/// any other text. After an update, the notch mentions it once and links here.
enum Changelog {
    struct Release: Identifiable {
        let version: String
        /// YYYY-MM-DD, as written in CHANGELOG.md.
        let date: String
        let changes: [String]
        var id: String { version }

        var formattedDate: String {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.dateFormat = "yyyy-MM-dd"
            guard let day = parser.date(from: date) else { return date }
            return day.formatted(date: .long, time: .omitted)
        }
    }

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    static func release(_ version: String) -> Release? { releases.first { $0.version == version } }

    /// Notes for the running version, or the newest ones if this build has none yet (a development build).
    static var featured: Release? { release(currentVersion) ?? releases.first }

    /// Set when this launch is the first one after an update; the notch then offers What's New once.
    private(set) static var updatedTo: String?

    private static let lastLaunchedKey = "lastLaunchedVersion"

    static func checkAtLaunch() {
        guard !PreviewRenderer.isRendering else { return }
        let defaults = UserDefaults.standard
        let current = currentVersion
        let previous = defaults.string(forKey: lastLaunchedKey)
        defaults.set(current, forKey: lastLaunchedKey)
        let updated: Bool
        if let previous {
            updated = current.compare(previous, options: .numeric) == .orderedDescending
        } else {
            // 1.0.3 and older didn't record the version: a finished welcome tour means Benek was used before.
            updated = defaults.object(forKey: "onboardingVersion") != nil && !OnboardingWindowController.shouldShowAtLaunch
        }
        guard updated, release(current) != nil else { return }
        updatedTo = current
        // Let the notch settle after launch first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            LiveActivityCenter.shared.show(.update, for: 12)
        }
    }

    static func showInSettings() {
        LiveActivityCenter.shared.dismissTransient()
        SettingsWindowController.shared.show(page: .about)
    }

    static func loadPreview() { updatedTo = releases.first?.version }
    static func clearPreview() { updatedTo = nil }
}

// MARK: - Views

/// Bulleted list of one release's changes.
struct ReleaseChangesList: View {
    let release: Changelog.Release

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(release.changes.enumerated()), id: \.offset) { _, change in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(verbatim: "•").foregroundStyle(.secondary)
                    Text(change).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every release, newest first (sheet from Settings › About).
struct VersionHistoryView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(Changelog.releases) { release in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Benek \(release.version)").font(.headline)
                                if release.version == Changelog.currentVersion {
                                    Text("Installed")
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 6).padding(.vertical, 1)
                                        .background(Capsule().fill(.quaternary))
                                }
                                Spacer()
                                Text(release.formattedDate).font(.caption).foregroundStyle(.secondary)
                            }
                            ReleaseChangesList(release: release)
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                Link("Full changelog on GitHub", destination: AppLinks.changelog)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 480, height: 460)
    }
}
