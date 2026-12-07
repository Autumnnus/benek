import AppKit
import Observation
import OSLog
import Security
import SwiftUI

/// AI providers whose usage limit/balance is tracked.
enum AIProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case claude, codex, gemini, antigravity, openrouter, deepseek, moonshot
    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .antigravity: "Antigravity"
        case .openrouter: "OpenRouter"
        case .deepseek: "DeepSeek"
        case .moonshot: "Kimi"
        }
    }

    /// Simple letter badge; no brand logo is used.
    var monogram: String {
        switch self {
        case .claude: "C"
        case .codex: "</>"
        case .gemini: "G"
        case .antigravity: "A"
        case .openrouter: "OR"
        case .deepseek: "DS"
        case .moonshot: "K"
        }
    }

    var tint: Color {
        switch self {
        case .claude: Color(red: 0.85, green: 0.47, blue: 0.34)
        case .codex: Color(white: 0.92)
        case .gemini: Color(red: 0.42, green: 0.56, blue: 1)
        case .antigravity: Color(red: 0.2, green: 0.72, blue: 0.62)
        case .openrouter: Color(red: 0.45, green: 0.42, blue: 0.95)
        case .deepseek: Color(red: 0.3, green: 0.45, blue: 0.95)
        case .moonshot: Color(red: 0.2, green: 0.75, blue: 0.85)
        }
    }

    /// Those that work with a key (the others read from the session on this computer).
    var needsAPIKey: Bool { [.openrouter, .deepseek, .moonshot].contains(self) }

    var dashboard: URL {
        let string = switch self {
        case .claude: "https://claude.ai/settings/usage"
        case .codex: "https://chatgpt.com/codex/settings/usage"
        case .gemini: "https://aistudio.google.com/usage"
        case .antigravity: "https://antigravity.google"
        case .openrouter: "https://openrouter.ai/settings/credits"
        case .deepseek: "https://platform.deepseek.com/usage"
        case .moonshot: "https://platform.moonshot.ai/console/account"
        }
        return URL(string: string)!
    }

    var setupHint: String {
        switch self {
        case .claude: String(localized: "Sign in to Claude Code (the claude command). The first time, macOS asks for keychain access.")
        case .codex: String(localized: "Sign in to Codex with your ChatGPT account (the codex command).")
        case .gemini: String(localized: "Sign in to Gemini CLI with your Google account (the gemini command).")
        case .antigravity: String(localized: "Open Antigravity; usage limits are read while the app is open.")
        case .openrouter, .deepseek, .moonshot: String(localized: "Enter your API key in Settings › AI.")
        }
    }
}

/// A single account at a provider. For Claude each login is a separate keychain item (CLI, VS Code…).
nonisolated struct AIAccount: Identifiable, Hashable, Sendable {
    let id: String
    let provider: AIProvider
    /// Claude: keychain service name or credentials file path; empty for the others.
    let source: String

    init(provider: AIProvider, source: String = "") {
        self.provider = provider
        self.source = source
        id = source.isEmpty ? provider.rawValue : "\(provider.rawValue)|\(source)"
    }
}

struct UsageWindow: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    /// 0...1
    let used: Double
    let resetsAt: Date?
}

struct ProviderUsage: Equatable, Sendable {
    let provider: AIProvider
    var plan: String?
    var windows: [UsageWindow] = []
    /// For providers with a balance, e.g. "$12,40".
    var balance: String?
    var balanceDetail: String?
    var updatedAt = Date()
    /// Description of the data source (e.g. "From Codex logs").
    var source: String?
    /// Text identifying the account (email); the identity that keeps the same account from being listed twice.
    var account: String?
    var accountID: String?

    /// The fullest window, for the compact view.
    var primary: UsageWindow? { windows.max { $0.used < $1.used } }
}

enum UsageError: Error, Equatable, Sendable {
    case notConfigured
    /// A login unused for a long time; not listed.
    case stale
    case expired(String)
    case failed(String)
    /// A keychain permission was needed in the background; no window was opened.
    case needsPermission

    var message: String {
        switch self {
        case .notConfigured: String(localized: "Not connected")
        case .stale: String(localized: "Not in use")
        case .expired(let text), .failed(let text): text
        case .needsPermission: String(localized: "Needs keychain access")
        }
    }
}

struct AIAlert {
    let account: AIAccount
    let title: String
    let detail: String
}

/// Usage-limit service that polls the accounts at set intervals. Session info and keys go only
/// to the relevant provider's own server (for Antigravity, the local server on this Mac);
/// only percentages are written to the log.
@Observable
final class AIUsageService {
    static let shared = AIUsageService()

    private(set) var accounts: [AIAccount] = []
    private(set) var usages: [String: ProviderUsage] = [:]
    private(set) var errors: [String: UsageError] = [:]
    private(set) var refreshing: Set<String> = []
    /// Secondary sources showing the same account (hidden).
    private(set) var duplicates: Set<String> = []
    /// Abandoned logins that have not refreshed for days (hidden).
    /// Unused logins; persistent, so the keychain is never touched for them at launch.
    private(set) var stale = Set(UserDefaults.standard.stringArray(forKey: "staleAIAccounts") ?? []) {
        didSet { UserDefaults.standard.set(Array(stale), forKey: "staleAIAccounts") }
    }
    /// The account selected in the tab (nil: overview).
    var selected: String?
    private(set) var alert: AIAlert?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pageVisible = false
    @ObservationIgnored private var lastLevels: [String: Double] = [:]
    @ObservationIgnored private var isPreview = false
    @ObservationIgnored private var previewAccounts: [AIAccount]?
    private let logger = Logger(subsystem: AppIdentity.subsystem, category: "AIUsage")

    /// Accounts listed in the tab.
    var listedAccounts: [AIAccount] {
        previewAccounts ?? accounts.filter { !duplicates.contains($0.id) && !stale.contains($0.id) }
    }

    func account(_ id: String?) -> AIAccount? {
        listedAccounts.first { $0.id == id }
    }

    /// If a provider has more than one account, the email is shown too.
    func subtitle(for account: AIAccount) -> String? {
        guard listedAccounts.filter({ $0.provider == account.provider }).count > 1 else { return nil }
        return usages[account.id]?.account ?? Self.sourceLabel(account.source)
    }

    func start() {
        discoverAccounts()
        reschedule()
        refreshAll(interactive: false)
    }

    func setPageVisible(_ visible: Bool) {
        guard !isPreview else { return }
        pageVisible = visible
        if visible {
            discoverAccounts()
            // A permission prompt may appear when the tab opens; the session that was read stays in memory for hours.
            refreshAll(interactive: !AppSettings.shared.claudeKeychainGranted, ifOlderThan: 45)
        }
        reschedule()
    }

    func reschedule() {
        timer?.invalidate()
        let interval: TimeInterval = pageVisible ? 60 : 300
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated {
                AIUsageService.shared.refreshAll(interactive: false)
            }
        }
        let meter = AppSettings.shared.aiMeterInNotch && !listedAccounts.isEmpty
        if LiveActivityCenter.shared.aiUsageActive != meter {
            withAnimation(.notchActivity) { LiveActivityCenter.shared.aiUsageActive = meter }
        }
    }

    // MARK: - Accounts

    func discoverAccounts() {
        guard !isPreview else { return }
        let disabled = Set(AppSettings.shared.disabledAIProviders)
        var found: [AIAccount] = []
        for provider in AIProvider.allCases where !disabled.contains(provider.rawValue) {
            switch provider {
            case .claude:
                found += AIFetchers.claudeSources().map { AIAccount(provider: .claude, source: $0) }
            default:
                if Self.isAvailable(provider) { found.append(AIAccount(provider: provider)) }
            }
        }
        if found != accounts {
            accounts = found
            logger.notice("accounts: \(found.map { $0.provider.rawValue + ($0.source.isEmpty ? "" : "[\(Self.sourceLabel($0.source))]") }.joined(separator: ", "), privacy: .public)")
        }
        if let selected, account(selected) == nil { self.selected = nil }
    }

    nonisolated static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static func isAvailable(_ provider: AIProvider) -> Bool {
        let files = FileManager.default
        return switch provider {
        case .claude: !AIFetchers.claudeSources().isEmpty
        case .codex: files.fileExists(atPath: home.appendingPathComponent(".codex/auth.json").path)
            || files.fileExists(atPath: home.appendingPathComponent(".codex/sessions").path)
        case .gemini: files.fileExists(atPath: home.appendingPathComponent(".gemini/oauth_creds.json").path)
        case .antigravity: NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.antigravity") != nil
            || files.fileExists(atPath: "/Applications/Antigravity.app")
        case .openrouter, .deepseek, .moonshot: APIKeyStore.get(provider) != nil
        }
    }

    /// "Claude Code-credentials-1a2b3c" → "1a2b3c"; file path → folder name.
    private static func sourceLabel(_ source: String) -> String {
        if source.hasPrefix("/") { return URL(fileURLWithPath: source).deletingLastPathComponent().lastPathComponent }
        let suffix = source.replacingOccurrences(of: "Claude Code-credentials", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "- "))
        return suffix.isEmpty ? String(localized: "default") : suffix
    }

    // MARK: - Refresh

    /// `interactive`: when false, the keychain permission window is never opened for Claude.
    func refreshAll(interactive: Bool, ifOlderThan age: TimeInterval = 0) {
        guard !isPreview else { return }
        for account in accounts {
            // Hidden logins (unused or resolving to the same account) are not polled in the background.
            if !interactive && (stale.contains(account.id) || duplicates.contains(account.id)) { continue }
            if age > 0, let usage = usages[account.id], usage.updatedAt.timeIntervalSinceNow > -age { continue }
            refresh(account, interactive: interactive)
        }
        reschedule()
    }

    func refresh(_ account: AIAccount, interactive: Bool = true) {
        guard !refreshing.contains(account.id) else { return }
        refreshing.insert(account.id)
        let known = (usages[account.id]?.account, usages[account.id]?.accountID)
        Task {
            let result = await AIFetchers.fetch(account, known: known, interactive: interactive)
            refreshing.remove(account.id)
            switch result {
            case .success(let usage):
                usages[account.id] = usage
                errors[account.id] = nil
                stale.remove(account.id)
                if account.provider == .claude { AppSettings.shared.claudeKeychainGranted = true }
                markDuplicates()
                logger.notice("\(account.provider.rawValue, privacy: .public)[\(Self.sourceLabel(account.source), privacy: .public)]: \(usage.windows.map { "\($0.id)=\(Int($0.used * 100))" }.joined(separator: " "), privacy: .public) \(usage.balance ?? "", privacy: .public)")
                checkThresholds(usage, account: account)
            case .failure(let error):
                errors[account.id] = error
                if error == .stale { stale.insert(account.id) }
                logger.notice("\(account.provider.rawValue, privacy: .public)[\(Self.sourceLabel(account.source), privacy: .public)] failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// If two sources resolve to the same account, keep the first.
    private func markDuplicates() {
        var seen: [String: String] = [:]
        var hidden: Set<String> = []
        for account in accounts {
            guard let identity = usages[account.id]?.accountID else { continue }
            let key = "\(account.provider.rawValue)|\(identity)"
            if seen[key] != nil { hidden.insert(account.id) } else { seen[key] = account.id }
        }
        if hidden != duplicates { duplicates = hidden }
    }

    /// Notify when it crosses the 80% and 95% thresholds, and when it resets after being full.
    private func checkThresholds(_ usage: ProviderUsage, account: AIAccount) {
        guard AppSettings.shared.aiAlerts, !duplicates.contains(account.id) else { return }
        for window in usage.windows {
            let key = "\(account.id).\(window.id)"
            let previous = lastLevels[key]
            lastLevels[key] = window.used
            guard let previous else { continue }
            let who = subtitle(for: account).map { "\(account.provider.name) (\($0))" } ?? account.provider.name
            // Lowercase inside a sentence ("weekly limit"); German capitalizes nouns, so those stay as they are.
            let language = Bundle.main.preferredLocalizations.first ?? "en"
            let title = language == "de" ? window.title : window.title.lowercased(with: Locale(identifier: language))
            let name = "\(who) · \(title)"
            if let threshold = [0.95, 0.8].first(where: { previous < $0 && window.used >= $0 }) {
                alert = AIAlert(account: account, title: String(format: String(localized: "%lld%% used"), Int(threshold * 100)),
                                detail: String(format: String(localized: "%@ limit is %lld%% used"), name,
                                               Int((window.used * 100).rounded())))
                LiveActivityCenter.shared.show(.aiAlert, for: 6)
            } else if previous >= 0.8 && window.used < 0.2 {
                alert = AIAlert(account: account, title: String(localized: "Limit reset"),
                                detail: String(localized: "\(name) limit has reset — you can use it again"))
                LiveActivityCenter.shared.show(.aiAlert, for: 6)
            }
        }
    }

    // MARK: - Preview

    func loadPreview(alert showAlert: Bool = false) {
        isPreview = true
        let hour: TimeInterval = 3600
        let work = AIAccount(provider: .claude, source: "Claude Code-credentials")
        let personal = AIAccount(provider: .claude, source: "Claude Code-credentials-7f3a")
        let codex = AIAccount(provider: .codex)
        let gemini = AIAccount(provider: .gemini)
        let antigravity = AIAccount(provider: .antigravity)
        let openrouter = AIAccount(provider: .openrouter)
        previewAccounts = [work, personal, codex, gemini, antigravity, openrouter]
        usages = [
            work.id: ProviderUsage(provider: .claude, plan: "Max", windows: [
                UsageWindow(id: "five_hour", title: String(localized: "5-hour"), used: 0.62, resetsAt: .now.addingTimeInterval(2.3 * hour)),
                UsageWindow(id: "seven_day", title: String(localized: "Weekly"), used: 0.38, resetsAt: .now.addingTimeInterval(80 * hour)),
                UsageWindow(id: "seven_day_opus", title: String(localized: "Weekly · Opus"), used: 0.21, resetsAt: .now.addingTimeInterval(80 * hour)),
            ], updatedAt: .now.addingTimeInterval(-90), account: "work@example.com"),
            personal.id: ProviderUsage(provider: .claude, plan: "Pro", windows: [
                UsageWindow(id: "five_hour", title: String(localized: "5-hour"), used: 0.12, resetsAt: .now.addingTimeInterval(4.1 * hour)),
                UsageWindow(id: "seven_day", title: String(localized: "Weekly"), used: 0.54, resetsAt: .now.addingTimeInterval(50 * hour)),
            ], updatedAt: .now.addingTimeInterval(-120), account: "personal@example.com"),
            codex.id: ProviderUsage(provider: .codex, plan: "Plus", windows: [
                UsageWindow(id: "primary", title: String(localized: "5-hour"), used: 0.05, resetsAt: .now.addingTimeInterval(4 * hour)),
                UsageWindow(id: "secondary", title: String(localized: "Weekly"), used: 0.88, resetsAt: .now.addingTimeInterval(30 * hour)),
            ], updatedAt: .now.addingTimeInterval(-600)),
            antigravity.id: ProviderUsage(provider: .antigravity, plan: "Pro", windows: [
                UsageWindow(id: "g3p", title: "Gemini 3 Pro", used: 0.4, resetsAt: .now.addingTimeInterval(3 * hour)),
                UsageWindow(id: "claude", title: "Claude Sonnet 4.5", used: 0.1, resetsAt: .now.addingTimeInterval(3 * hour)),
            ]),
            openrouter.id: ProviderUsage(provider: .openrouter, windows: [
                UsageWindow(id: "credits", title: String(localized: "Credits"), used: 0.31, resetsAt: nil),
            ], balance: "$13,75", balanceDetail: String(format: String(localized: "remaining · total $%.2f, spent $%.2f"), 20.0, 6.25)),
        ]
        errors = [gemini.id: .expired(String(localized: "Session expired — run the gemini command once"))]
        selected = work.id
        if showAlert {
            alert = AIAlert(account: work, title: String(format: String(localized: "%lld%% used"), 80),
                            detail: String(format: String(localized: "%@ limit is %lld%% used"),
                                           "Claude · " + String(localized: "5-hour"), 82))
        }
    }
}

/// API keys entered by the user; in the app's own keychain item.
enum APIKeyStore {
    private nonisolated static let service = "\(AppIdentity.bundleID).ai-keys"

    nonisolated static func get(_ provider: AIProvider) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: provider.rawValue,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        return key
    }

    nonisolated static func set(_ key: String?, for provider: AIProvider) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: provider.rawValue]
        SecItemDelete(base as CFDictionary)
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return }
        var item = base
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
