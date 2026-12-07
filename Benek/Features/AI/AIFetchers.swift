import Darwin
import Foundation
import Security

/// Background jobs that read usage from provider servers.
nonisolated enum AIFetchers {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    /// `known`: previously found account identifier; if set, the profile is not queried again.
    /// `interactive`: when false, no keychain permission prompt is shown (background refreshes).
    static func fetch(_ account: AIAccount, known: (account: String?, id: String?) = (nil, nil),
                      interactive: Bool = true) async -> Result<ProviderUsage, UsageError> {
        do {
            return .success(try await {
                switch account.provider {
                case .claude: try await fetchClaude(source: account.source, known: known, interactive: interactive)
                case .codex: try await fetchCodex()
                case .gemini: try await fetchGemini()
                case .antigravity: try await fetchAntigravity()
                case .openrouter: try await fetchOpenRouter()
                case .deepseek: try await fetchDeepSeek()
                case .moonshot: try await fetchMoonshot()
                }
            }())
        } catch let error as UsageError {
            return .failure(error)
        } catch {
            return .failure(.failed(String(localized: "Couldn’t connect")))
        }
    }

    // MARK: - Claude

    private static let claudeService = "Claude Code-credentials"

    /// All Claude Code logins on this Mac: every "Claude Code-credentials…" keychain item
    /// (different config folders use separate items) and ~/.claude*/.credentials.json files.
    /// Only item names are inspected; no content is requested, so no permission prompt appears.
    static func claudeSources() -> [String] {
        var sources: [String] = []
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecReturnAttributes as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitAll]
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let items = result as? [[String: Any]] {
            let claude = items.filter { ($0[kSecAttrService as String] as? String)?.hasPrefix(claudeService) == true }
            // Claude Code rewrites an in-use login every few hours; an item unchanged for two days is abandoned.
            // The modification date is known without reading the content (no permission prompt).
            let recent = claude.filter { ($0[kSecAttrModificationDate as String] as? Date).map { $0 > .now.addingTimeInterval(-2 * 86400) } ?? true }
            let services = (recent.isEmpty ? claude : recent).compactMap { $0[kSecAttrService as String] as? String }
            // Default item first.
            sources += Set(services).sorted { ($0 == claudeService ? "" : $0) < ($1 == claudeService ? "" : $1) }
        }
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        for folder in folders.sorted() where folder.hasPrefix(".claude") {
            let file = home.appendingPathComponent(folder).appendingPathComponent(".credentials.json")
            if FileManager.default.fileExists(atPath: file.path) { sources.append(file.path) }
        }
        return sources
    }

    /// In-memory copy of the session that was read. The keychain is re-read not on every refresh, only when the token
    /// expires or the server rejects it; so the permission prompt is needed at most every few hours.
    private final class CredentialCache: @unchecked Sendable {
        struct Entry {
            let data: Data
            let expires: Date?
            let readAt: Date
        }

        private let lock = NSLock()
        private var entries: [String: Entry] = [:]

        func get(_ source: String) -> Entry? { lock.withLock { entries[source] } }
        func set(_ entry: Entry, for source: String) { lock.withLock { entries[source] = entry } }
        func remove(_ source: String) { lock.withLock { _ = entries.removeValue(forKey: source) } }
    }

    private static let credentialCache = CredentialCache()
    private static let keychainLock = NSLock()

    private static func claudeCredentialData(_ source: String, interactive: Bool) throws(UsageError) -> Data {
        if source.hasPrefix("/") {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: source)) else { throw .notConfigured }
            return data
        }
        if let cached = credentialCache.get(source) {
            let valid = cached.expires.map { $0 > .now.addingTimeInterval(60) } ?? true
            // Also probe an expired (unused) login once every half hour, not on every refresh.
            if valid || Date.now.timeIntervalSince(cached.readAt) < 1800 { return cached.data }
        }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: source,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        // Don't show a permission prompt in the background; return an error if access is needed. Claude Code's item is in the old-style
        // (file-based) keychain; only this setting suppresses the permission prompt there.
        // The setting is process-wide, so reads are serialized.
        var result: CFTypeRef?
        let status = keychainLock.withLock {
            if !interactive { SecKeychainSetUserInteractionAllowed(false) }
            defer { if !interactive { SecKeychainSetUserInteractionAllowed(true) } }
            return SecItemCopyMatching(query as CFDictionary, &result)
        }
        if status == errSecInteractionNotAllowed || status == errSecAuthFailed { throw .needsPermission }
        guard status == errSecSuccess, let data = result as? Data else {
            throw status == errSecUserCanceled ? .needsPermission : .notConfigured
        }
        let oauth = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["claudeAiOauth"] as? [String: Any]
        let expires = (oauth?["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        credentialCache.set(.init(data: data, expires: expires, readAt: .now), for: source)
        return data
    }

    // Claude Code's OAuth session → plan usage (5-hour + weekly windows).
    private static func fetchClaude(source: String, known: (account: String?, id: String?), interactive: Bool) async throws -> ProviderUsage {
        let data = try claudeCredentialData(source, interactive: interactive)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String else { throw UsageError.notConfigured }
        if let expires = oauth["expiresAt"] as? Double, Date(timeIntervalSince1970: expires / 1000) < .now {
            // Claude Code renews in-use logins every few hours; a login not renewed for days is abandoned.
            if Date(timeIntervalSince1970: expires / 1000) < .now.addingTimeInterval(-2 * 86400) { throw UsageError.stale }
            throw UsageError.expired(String(localized: "Updates the next time you use Claude Code with this sign-in"))
        }
        func request(_ path: String) -> URLRequest {
            var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/\(path)")!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
            return request
        }
        async let profile: [String: Any]? = known.id == nil ? try? await send(request("profile")) : nil
        let body: [String: Any]
        do {
            body = try await send(request("usage"))
        } catch let error as UsageError {
            // Claude Code may have refreshed the token early: re-read from the keychain on the next attempt.
            if case .expired = error { credentialCache.remove(source) }
            throw error
        }
        let titles: [String: String] = ["five_hour": String(localized: "5-hour"), "seven_day": String(localized: "Weekly"),
                                        "seven_day_opus": String(localized: "Weekly · Opus"),
                                        "seven_day_sonnet": String(localized: "Weekly · Sonnet")]
        let order = ["five_hour", "seven_day", "seven_day_sonnet", "seven_day_opus"]
        var usage = ProviderUsage(provider: .claude)
        usage.plan = (oauth["subscriptionType"] as? String)?.capitalized
        for key in order {
            guard let window = body[key] as? [String: Any], let value = number(window["utilization"]) else { continue }
            // Don't show model windows that were never used.
            if key != "five_hour" && key != "seven_day" && value == 0 { continue }
            usage.windows.append(UsageWindow(id: key, title: titles[key] ?? key, used: value / 100,
                                             resetsAt: date(window["resets_at"])))
        }
        if let extra = body["extra_usage"] as? [String: Any], extra["is_enabled"] as? Bool == true,
           let used = number(extra["used_credits"]) {
            let limit = number(extra["monthly_limit"])
            usage.balance = String(format: "$%.2f", used / 100)
            usage.balanceDetail = limit.map { String(format: String(localized: "extra usage · monthly limit $%.0f"), $0 / 100) }
                ?? String(localized: "extra usage")
        }
        if let profile = await profile {
            let account = profile["account"] as? [String: Any]
            usage.account = (account?["email_address"] ?? account?["email"]) as? String
            usage.accountID = account?["uuid"] as? String ?? usage.account
        } else {
            usage.account = known.account
            usage.accountID = known.id
        }
        return usage
    }

    // MARK: - Codex

    // ChatGPT session → 5-hour and weekly window; failing that, the latest value from Codex's own logs.
    private static func fetchCodex() async throws -> ProviderUsage {
        if let usage = try? await fetchCodexOnline() { return usage }
        if let usage = codexFromLogs() { return usage }
        throw UsageError.expired(String(localized: "No Codex session found — sign in with codex"))
    }

    private static func fetchCodexOnline() async throws -> ProviderUsage {
        let file = home.appendingPathComponent(".codex/auth.json")
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = json["tokens"] as? [String: Any],
              let token = tokens["access_token"] as? String else { throw UsageError.notConfigured }
        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let account = tokens["account_id"] as? String {
            request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        let body = try await send(request)
        var usage = ProviderUsage(provider: .codex)
        usage.plan = (body["plan_type"] as? String)?.capitalized
        usage.account = body["email"] as? String
        let limits = body["rate_limit"] as? [String: Any]
        for (key, fallback) in [("primary_window", String(localized: "5-hour")), ("secondary_window", String(localized: "Weekly"))] {
            guard let window = limits?[key] as? [String: Any], let used = number(window["used_percent"]) else { continue }
            let seconds = number(window["limit_window_seconds"])
            usage.windows.append(UsageWindow(id: key, title: seconds.map { windowTitle(minutes: $0 / 60) } ?? fallback,
                                             used: used / 100,
                                             resetsAt: number(window["reset_at"]).map { Date(timeIntervalSince1970: $0) }))
        }
        if let credits = body["credits"] as? [String: Any], credits["has_credits"] as? Bool == true,
           let balance = credits["balance"] as? String {
            usage.balance = String(localized: "\(balance) credits")
        }
        guard !usage.windows.isEmpty else { throw UsageError.failed(String(localized: "Unexpected response")) }
        return usage
    }

    /// The last "rate_limits" line in the newest session log (only that field is read).
    private static func codexFromLogs() -> ProviderUsage? {
        let root = home.appendingPathComponent(".codex/sessions")
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else { return nil }
        var newest: (URL, Date)?
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if newest == nil || modified > newest!.1 { newest = (url, modified) }
        }
        guard let (url, modified) = newest, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        // The last 256 KB is enough.
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 262_144 ? size - 262_144 : 0)
        guard let tail = try? handle.readToEnd(), let text = String(data: tail, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let limits = findValue(forKey: "rate_limits", in: json) as? [String: Any] else { continue }
            var usage = ProviderUsage(provider: .codex)
            usage.plan = (limits["plan_type"] as? String)?.capitalized
            usage.updatedAt = modified
            usage.source = String(localized: "From Codex logs")
            for key in ["primary", "secondary"] {
                guard let window = limits[key] as? [String: Any], let used = number(window["used_percent"]) else { continue }
                var resets = number(window["resets_at"]).map { Date(timeIntervalSince1970: $0) }
                // If the reset in the log is already in the past, the window has emptied.
                let current = resets.map { $0 < .now } == true ? 0 : used / 100
                if resets.map({ $0 < .now }) == true { resets = nil }
                usage.windows.append(UsageWindow(id: key, title: windowTitle(minutes: number(window["window_minutes"]) ?? 0),
                                                 used: current, resetsAt: resets))
            }
            return usage.windows.isEmpty ? nil : usage
        }
        return nil
    }

    // MARK: - Gemini

    // Gemini CLI: Google session → daily request quota per model.
    private static func fetchGemini() async throws -> ProviderUsage {
        let file = home.appendingPathComponent(".gemini/oauth_creds.json")
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String else { throw UsageError.notConfigured }
        if let expiry = number(json["expiry_date"]), Date(timeIntervalSince1970: expiry / 1000) < .now {
            throw UsageError.expired(String(localized: "Session expired — run the gemini command once"))
        }
        func post(_ method: String, _ payload: [String: Any]) async throws -> [String: Any] {
            var request = URLRequest(url: URL(string: "https://cloudcode-pa.googleapis.com/v1internal:\(method)")!)
            request.httpMethod = "POST"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            return try await send(request)
        }
        let assist = try await post("loadCodeAssist", ["metadata": ["ideType": "IDE_UNSPECIFIED",
                                                                    "platform": "PLATFORM_UNSPECIFIED",
                                                                    "pluginType": "GEMINI"]])
        var usage = ProviderUsage(provider: .gemini)
        usage.plan = (assist["currentTier"] as? [String: Any])?["name"] as? String
        let project = assist["cloudaicompanionProject"] as? String
            ?? (assist["cloudaicompanionProject"] as? [String: Any])?["id"] as? String
        let quota = try await post("retrieveUserQuota", project.map { ["project": $0] } ?? [:])
        let buckets = quota["buckets"] as? [[String: Any]] ?? []
        for bucket in buckets {
            guard let model = bucket["modelId"] as? String, let remaining = number(bucket["remainingFraction"]),
                  !model.hasSuffix("_vertex") else { continue }
            let title = model.replacingOccurrences(of: "gemini-", with: "").replacingOccurrences(of: "-", with: " ")
                .capitalized
            usage.windows.append(UsageWindow(id: model, title: title, used: max(0, min(1, 1 - remaining)),
                                             resetsAt: date(bucket["resetTime"])))
        }
        usage.windows.sort { $0.used > $1.used }
        guard !usage.windows.isEmpty else { throw UsageError.failed(String(localized: "No usage limit data received")) }
        return usage
    }

    // MARK: - Antigravity

    /// While Antigravity is open, its own language server listens on a local port on this Mac; the quota is queried from there
    /// with the session key the app provides at launch. The request never leaves the computer.
    private static func fetchAntigravity() async throws -> ProviderUsage {
        guard let server = antigravityServer() else {
            throw UsageError.failed(String(localized: "Antigravity isn’t open — open it to see usage limits"))
        }
        let session = URLSession(configuration: .ephemeral, delegate: LocalhostTrust(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let payload: [String: Any] = ["metadata": ["ideName": "antigravity", "extensionName": "antigravity",
                                                   "locale": "en"]]
        var lastError: Error = UsageError.failed(String(localized: "Antigravity didn’t respond"))
        for port in server.ports {
            for scheme in ["https", "http"] {
                var request = URLRequest(url: URL(string: "\(scheme)://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/GetUserStatus")!)
                request.httpMethod = "POST"
                request.timeoutInterval = 4
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
                request.setValue(server.token, forHTTPHeaderField: "X-Codeium-Csrf-Token")
                request.httpBody = try JSONSerialization.data(withJSONObject: payload)
                do {
                    let body = try await send(request, session: session)
                    return try antigravityUsage(body)
                } catch {
                    lastError = error
                }
            }
        }
        throw lastError
    }

    private static func antigravityUsage(_ body: [String: Any]) throws -> ProviderUsage {
        guard let configs = findValue(forKey: "clientModelConfigs", in: body) as? [[String: Any]] else {
            throw UsageError.failed(String(localized: "Unexpected response (\(body.keys.sorted().joined(separator: ",")))"))
        }
        var usage = ProviderUsage(provider: .antigravity)
        let status = body["userStatus"] as? [String: Any] ?? body
        usage.plan = findValue(forKey: "planName", in: status) as? String
        usage.account = status["email"] as? String
        for (index, config) in configs.enumerated() {
            // If neither the remaining fraction nor the reset time exists, the model isn't tracked by quota.
            guard let quota = config["quotaInfo"] as? [String: Any],
                  quota["remainingFraction"] != nil || quota["resetTime"] != nil else { continue }
            let label = config["label"] as? String ?? String(localized: "Model \(index + 1)")
            // Protobuf JSON omits zero values: if the field is missing, the quota is used up.
            let remaining = number(quota["remainingFraction"]) ?? 0
            usage.windows.append(UsageWindow(id: "\(index)-\(label)", title: label, used: max(0, min(1, 1 - remaining)),
                                             resetsAt: date(quota["resetTime"])))
        }
        guard !usage.windows.isEmpty else { throw UsageError.failed(String(localized: "No usage limit data received")) }
        return usage
    }

    /// Antigravity's language server process: session key and the ports it listens on.
    private static func antigravityServer() -> (token: String, ports: [Int])? {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return nil }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var path = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(max(0, filled))) where pid > 0 {
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { continue }
            let executable = String(cString: path)
            guard executable.contains("Antigravity.app"),
                  (executable as NSString).lastPathComponent.hasPrefix("language_server") else { continue }
            let args = arguments(of: pid)
            guard let token = value(of: "--csrf_token", in: args) else { continue }
            let extensionPort = value(of: "--extension_server_port", in: args).flatMap(Int.init)
            let ports = listeningPorts(of: pid).filter { $0 != extensionPort }
            if !ports.isEmpty { return (token, ports) }
        }
        return nil
    }

    private static func value(of flag: String, in args: [String]) -> String? {
        for (index, arg) in args.enumerated() {
            if arg == flag, index + 1 < args.count { return args[index + 1] }
            if arg.hasPrefix(flag + "=") { return String(arg.dropFirst(flag.count + 1)) }
        }
        return nil
    }

    /// KERN_PROCARGS2: [argc][executable path\0…][argv0\0argv1\0…].
    private static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        let argc = Int(buffer.withUnsafeBytes { $0.load(as: Int32.self) })
        var index = 4
        while index < size && buffer[index] != 0 { index += 1 }
        while index < size && buffer[index] == 0 { index += 1 }
        var args: [String] = []
        while index < size && args.count < argc {
            let start = index
            while index < size && buffer[index] != 0 { index += 1 }
            args.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return args
    }

    private static func listeningPorts(of pid: pid_t) -> [Int] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-a", "-p", "\(pid)", "-iTCP", "-sTCP:LISTEN", "-Fn"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
        var ports: [Int] = []
        for line in lines where line.hasPrefix("n") {
            if let port = line.split(separator: ":").last.flatMap({ Int($0) }), !ports.contains(port) { ports.append(port) }
        }
        return ports
    }

    // MARK: - Keyed providers (balance)

    private static func keyedRequest(_ provider: AIProvider, _ url: String) throws -> URLRequest {
        guard let key = APIKeyStore.get(provider) else { throw UsageError.notConfigured }
        var request = URLRequest(url: URL(string: url)!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    private static func fetchOpenRouter() async throws -> ProviderUsage {
        let body = try await send(try keyedRequest(.openrouter, "https://openrouter.ai/api/v1/credits"))
        guard let data = body["data"] as? [String: Any], let total = number(data["total_credits"]),
              let used = number(data["total_usage"]) else { throw UsageError.failed(String(localized: "Unexpected response")) }
        var usage = ProviderUsage(provider: .openrouter)
        usage.balance = String(format: "$%.2f", total - used)
        usage.balanceDetail = String(format: String(localized: "remaining · total $%.2f, spent $%.2f"), total, used)
        if total > 0 {
            usage.windows = [UsageWindow(id: "credits", title: String(localized: "Credits"), used: min(1, used / total), resetsAt: nil)]
        }
        return usage
    }

    private static func fetchDeepSeek() async throws -> ProviderUsage {
        let body = try await send(try keyedRequest(.deepseek, "https://api.deepseek.com/user/balance"))
        guard let info = (body["balance_infos"] as? [[String: Any]])?.first else { throw UsageError.failed(String(localized: "Unexpected response")) }
        var usage = ProviderUsage(provider: .deepseek)
        let currency = info["currency"] as? String ?? ""
        let symbol = currency == "USD" ? "$" : (currency == "CNY" ? "¥" : "\(currency) ")
        usage.balance = "\(symbol)\(info["total_balance"] as? String ?? "0")"
        usage.balanceDetail = body["is_available"] as? Bool == false
            ? String(localized: "insufficient balance") : String(localized: "remaining balance")
        return usage
    }

    private static func fetchMoonshot() async throws -> ProviderUsage {
        let body = try await send(try keyedRequest(.moonshot, "https://api.moonshot.ai/v1/users/me/balance"))
        guard let data = body["data"] as? [String: Any], let available = number(data["available_balance"]) else {
            throw UsageError.failed(String(localized: "Unexpected response"))
        }
        var usage = ProviderUsage(provider: .moonshot)
        usage.balance = String(format: "$%.2f", available)
        usage.balanceDetail = String(localized: "available balance")
        return usage
    }

    // MARK: - Helpers

    private static func send(_ request: URLRequest, session: URLSession = .shared) async throws -> [String: Any] {
        var request = request
        if request.timeoutInterval > 15 { request.timeoutInterval = 15 }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: break
        case 401, 403: throw UsageError.expired(String(localized: "Access denied — sign in again or update the key"))
        case 429: throw UsageError.failed(String(localized: "Too many requests — will refresh shortly"))
        default: throw UsageError.failed(String(localized: "Server error (\(status))"))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageError.failed(String(localized: "Unexpected response"))
        }
        return json
    }

    static func findValue(forKey key: String, in object: Any) -> Any? {
        if let dict = object as? [String: Any] {
            if let value = dict[key] { return value }
            for value in dict.values { if let found = findValue(forKey: key, in: value) { return found } }
        } else if let array = object as? [Any] {
            for value in array { if let found = findValue(forKey: key, in: value) { return found } }
        }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber: number.doubleValue
        case let string as String: Double(string)
        default: nil
        }
    }

    /// Fractional seconds like "2025-11-04T04:59:59.943648+00:00" are also parsed.
    private static func date(_ value: Any?) -> Date? {
        guard let string = value as? String else { return nil }
        let trimmed = string.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: trimmed)
    }

    private static func windowTitle(minutes: Double) -> String {
        switch minutes {
        case 0: String(localized: "Window")
        case ..<1440: String(localized: "\(Int((minutes / 60).rounded()))-hour")
        case 10080: String(localized: "Weekly")
        case 1440: String(localized: "Daily")
        default: String(localized: "\(Int((minutes / 1440).rounded()))-day")
        }
    }
}

/// Antigravity's local server uses a self-signed certificate; it is accepted only for 127.0.0.1.
nonisolated final class LocalhostTrust: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.host == "127.0.0.1", let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
