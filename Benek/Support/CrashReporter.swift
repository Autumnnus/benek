import AppKit
import OSLog

/// When the app crashes macOS writes an .ips report into `~/Library/Logs/DiagnosticReports`. At launch, new reports
/// are read: the user is told what happened and a readable note is produced for the developer. While running, a small watchdog
/// process monitors the app; if the app dies and a crash report appears it reopens the app (not on a normal quit).
enum CrashReporter {
    struct Crash {
        let date: Date
        let report: URL
        let version: String
        let system: String
        let exception: String
        let message: String?
        let location: String?
        let thread: String
        let frames: [String]
    }

    private static let log = Logger(subsystem: AppIdentity.subsystem, category: "crash")
    private static let lastScanKey = "crashReporter.lastScan"
    private static let recentKey = "crashReporter.recent"
    private static var watchdog: Process?

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    static let notesDirectory = AppIdentity.logsDirectory.appendingPathComponent("Crashes", isDirectory: true)
    private static let reportDirectories = ["Library/Logs/DiagnosticReports", "Library/Logs/DiagnosticReports/Retired"]
        .map { home.appendingPathComponent($0, isDirectory: true) }
    private static let launchStamp = notesDirectory.deletingLastPathComponent().appendingPathComponent(".launch")

    static func start() {
        try? FileManager.default.createDirectory(at: notesDirectory, withIntermediateDirectories: true)
        let crashes = newReports().compactMap(parse)
        let notes = crashes.compactMap(writeNote)
        if !crashes.isEmpty {
            for crash in crashes {
                log.fault("Previous crash: \(crash.exception) \(crash.message ?? "") @ \(crash.location ?? "?")")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { tellUser(about: crashes, notes: notes) }
        }
        // Avoid an infinite loop if it crashes repeatedly at launch: after 3 crashes in 10 minutes, stop reopening it automatically.
        let recent = recordRecent(crashes.map(\.date))
        if recent < 3 { startWatchdog() } else { log.error("Crashing frequently; automatic reopen is disabled for this session") }
    }

    // MARK: - Reports

    /// Reports for this app written since the last scan; on first launch, the last day's reports.
    private static func newReports() -> [URL] {
        let defaults = UserDefaults.standard
        let since = defaults.object(forKey: lastScanKey) as? Date ?? .now.addingTimeInterval(-86_400)
        defaults.set(Date.now, forKey: lastScanKey)
        let prefix = ProcessInfo.processInfo.processName + "-"
        var found: [(URL, Date)] = []
        for directory in reportDirectories {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in files where file.lastPathComponent.hasPrefix(prefix) && file.pathExtension == "ips" {
                guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      date > since else { continue }
                found.append((file, date))
            }
        }
        return found.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// .ips: the first line is a summary JSON, the rest is the detail JSON.
    static func parse(_ url: URL) -> Crash? {
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let split = text.firstIndex(of: "\n"),
              let header = json(text[..<split]), let body = json(text[split...]) else { return nil }
        let images = (body["usedImages"] as? [[String: Any]])?.map { $0["name"] as? String ?? "?" } ?? []
        let threads = body["threads"] as? [[String: Any]] ?? []
        let faulting = body["faultingThread"] as? Int ?? 0
        let thread = threads.first { $0["triggered"] as? Bool == true } ?? (threads.indices.contains(faulting) ? threads[faulting] : [:])
        let frames = (thread["frames"] as? [[String: Any]] ?? []).map { frame -> (image: String, symbol: String) in
            let index = frame["imageIndex"] as? Int ?? -1
            let image = images.indices.contains(index) ? images[index] : "?"
            let symbol = frame["symbol"] as? String ?? String(format: "+0x%x", frame["imageOffset"] as? Int ?? 0)
            return (image, symbol)
        }

        let appName = ProcessInfo.processInfo.processName
        let runtimePrefix = "Swift runtime failure: "
        let runtimeFailure = frames.first { $0.symbol.hasPrefix(runtimePrefix) }.map { String($0.symbol.dropFirst(runtimePrefix.count)) }
        let asi = (body["asi"] as? [String: [String]])?.values.flatMap { $0 }.first
        let location = frames.first { $0.image == appName && !$0.symbol.hasPrefix(runtimePrefix) }?.symbol
            ?? frames.first?.symbol

        let exception = body["exception"] as? [String: Any]
        let termination = body["termination"] as? [String: Any]
        var exceptionText = exception?["type"] as? String ?? termination?["indicator"] as? String ?? "bilinmiyor"
        if let signal = exception?["signal"] as? String { exceptionText += " (\(signal))" }

        var threadText = "Thread \(threads.firstIndex { $0["triggered"] as? Bool == true } ?? faulting)"
        if let queue = thread["queue"] as? String { threadText += ", kuyruk: \(queue)" }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
        let version = "\(header["app_version"] as? String ?? "?") (\(header["build_version"] as? String ?? "?"))"
        return Crash(date: date, report: url, version: version, system: header["os_version"] as? String ?? "?",
                     exception: exceptionText, message: runtimeFailure ?? asi, location: location, thread: threadText,
                     frames: frames.prefix(30).map { "\($0.image)  \($0.symbol)" })
    }

    private static func json(_ text: Substring) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: - Developer note

    static func note(for crash: Crash) -> String {
        var lines = [
            "# Benek crash report",
            "",
            "- Time: \(crash.date.formatted(date: .long, time: .standard))",
            "- Version: \(crash.version)",
            "- macOS: \(crash.system)",
            "- Error: \(crash.exception)",
        ]
        if let message = crash.message { lines.append("- Message: \(message)") }
        if let location = crash.location { lines.append("- Location: `\(location)`") }
        lines += ["", "## Crashed thread (\(crash.thread))", "", "```"]
        lines += crash.frames.enumerated().map { "\($0.offset)  \($0.element)" }
        lines += ["```", "", "Original report: \(crash.report.path)", ""]
        return lines.joined(separator: "\n")
    }

    private static func writeNote(_ crash: Crash) -> URL? {
        let name = crash.report.deletingPathExtension().lastPathComponent + ".md"
        let url = notesDirectory.appendingPathComponent(name)
        do {
            try note(for: crash).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            log.error("Could not write crash note: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - User

    private static func tellUser(about crashes: [Crash], notes: [URL]) {
        guard let crash = crashes.last else { return }
        let when = Calendar.current.isDateInToday(crash.date)
            ? crash.date.formatted(date: .omitted, time: .shortened)
            : crash.date.formatted(date: .abbreviated, time: .shortened)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = crashes.count == 1
            ? String(localized: "Benek quit unexpectedly")
            : String(localized: "Benek quit unexpectedly \(crashes.count) times")
        var info = String(localized: "It quit because of an error at \(when) and was reopened.")
        if let location = crash.location { info += "\n\n" + String(localized: "Error location: \(location)") }
        if let message = crash.message { info += "\n\(message)" }
        info += "\n\n" + String(localized: "A detailed note for the developer is ready. “Report on GitHub” copies it and opens a new report page where you can paste it.")
        alert.informativeText = info
        // Order: OK, Report on GitHub, Copy Note, (Show Note).
        alert.addButton(withTitle: String(localized: "OK"))
        alert.addButton(withTitle: String(localized: "Report on GitHub"))
        alert.addButton(withTitle: String(localized: "Copy Note"))
        if !notes.isEmpty { alert.addButton(withTitle: String(localized: "Show Note")) }
        NSApp.activate()
        let copyNote = {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(crashes.map(note(for:)).joined(separator: "\n---\n\n"), forType: .string)
        }
        switch alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue {
        case 1:
            // The note is not added to the URL (it may contain file paths); it is copied to the clipboard and the user pastes it into the page themselves.
            copyNote()
            NSWorkspace.shared.open(AppLinks.newIssue)
        case 2:
            copyNote()
        case 3:
            NSWorkspace.shared.activateFileViewerSelecting(notes)
        default:
            break
        }
    }

    // MARK: - Watchdog

    /// Stores the crashes of the last 10 minutes and returns their count.
    private static func recordRecent(_ dates: [Date]) -> Int {
        let defaults = UserDefaults.standard
        let cutoff = Date.now.addingTimeInterval(-600)
        let recent = ((defaults.array(forKey: recentKey) as? [Date] ?? []) + dates).filter { $0 > cutoff }
        defaults.set(recent, forKey: recentKey)
        return recent.count
    }

    /// When the app dies, waits 20 seconds for a crash report; if one arrives it reopens the app.
    /// On a normal quit or a reinstall (no report) it does nothing.
    private static let watchdogScript = """
    while kill -0 "$1" 2>/dev/null; do sleep 2; done
    i=0
    while [ $i -lt 20 ]; do
      if [ -n "$(find "$HOME/Library/Logs/DiagnosticReports" -maxdepth 1 -name "$4-*.ips" -newer "$2" 2>/dev/null)" ]; then
        sleep 1
        exec /usr/bin/open "$3"
      fi
      i=$((i + 1))
      sleep 1
    done
    """

    private static func startWatchdog() {
        FileManager.default.createFile(atPath: launchStamp.path, contents: nil)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", watchdogScript, "watchdog", String(getpid()), launchStamp.path,
                             Bundle.main.bundlePath, ProcessInfo.processInfo.processName]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            watchdog = process
        } catch {
            log.error("Could not start watchdog: \(error.localizedDescription)")
        }
    }
}
