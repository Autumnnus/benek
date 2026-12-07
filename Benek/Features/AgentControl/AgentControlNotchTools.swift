import SwiftUI

/// MCP tools that use the notch itself: messages, progress, questions, timers, the shelf, music, and what Benek knows
/// about the Mac. Tools that read personal data (calendar, clipboard history, notifications) are checked for their
/// separate permission in `AgentControl.handle` before they get here.
extension AgentControl {
    /// nil if the tool isn't one of these.
    func handleNotchTool(_ tool: String, _ arguments: [String: Any], client: String) async throws -> [String: Any]? {
        switch tool {
        case "show_message": return text(try showMessage(arguments, client: client))
        case "show_progress": return text(try showProgress(arguments, client: client))
        case "ask_user": return text(try await askUser(arguments, client: client))
        case "start_timer": return text(try startTimer(arguments, client: client))
        case "add_to_shelf": return text(try addToShelf(arguments, client: client))
        case "media": return text(try media(arguments, client: client))
        case "get_status": return text(try json(await status()))
        case "get_calendar": return text(try json(calendar(arguments)))
        case "get_clipboard": return text(try json(clipboard(arguments)))
        case "get_notifications": return text(try json(notifications(arguments)))
        default: return nil
        }
    }

    // MARK: - Notch

    private func string(_ value: Any?, _ name: String, max: Int) throws -> String {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            throw ToolError("Pass \(name) as text.")
        }
        return String(text.prefix(max))
    }

    private func showMessage(_ arguments: [String: Any], client: String) throws -> String {
        let title = try string(arguments["title"], "title", max: 40)
        let message = (arguments["message"] as? String).map { String($0.prefix(140)) } ?? ""
        let tint = NoticeTint(rawValue: arguments["style"] as? String ?? "") ?? .plain
        let symbol: String? = switch tint {
        case .plain: nil
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
        let seconds = min(30, max(3, (arguments["seconds"] as? NSNumber)?.doubleValue ?? 6))
        show(Notice(client: client, provider: Self.provider(for: client), title: title, summary: message, undo: nil,
                    symbol: symbol, tint: tint), for: seconds)
        if tint == .error || tint == .warning, AppSettings.shared.soundEffects { NSSound(named: "Funk")?.play() }
        return "Shown in the notch for \(Int(seconds)) seconds."
    }

    private func showProgress(_ arguments: [String: Any], client: String) throws -> String {
        let center = LiveActivityCenter.shared
        if arguments["done"] as? Bool == true {
            let title = (arguments["title"] as? String).map { String($0.prefix(40)) } ?? progress?.title ?? String(localized: "Done")
            let failed = arguments["failed"] as? Bool == true
            endProgress()
            show(Notice(client: client, provider: Self.provider(for: client), title: title,
                        summary: (arguments["detail"] as? String).map { String($0.prefix(140)) } ?? "", undo: nil,
                        symbol: failed ? "xmark.octagon.fill" : "checkmark.circle.fill", tint: failed ? .error : .success), for: 5)
            if AppSettings.shared.soundEffects { NSSound(named: failed ? "Funk" : "Glass")?.play() }
            return "Marked as done."
        }
        let title = try string(arguments["title"] ?? progress?.title, "title", max: 40)
        var value = -1.0
        if let number = (arguments["progress"] as? NSNumber)?.doubleValue, number.isFinite {
            value = min(1, max(0, number > 1 ? number / 100 : number))
        }
        let detail = (arguments["detail"] as? String).map { String($0.prefix(100)) } ?? ""
        progress = Notice(client: client, provider: Self.provider(for: client), title: title, summary: detail, undo: nil,
                          progress: value)
        if !center.agentProgressActive {
            withAnimation(.notchActivity) { center.agentProgressActive = true }
        }
        // If the tool stops reporting (it crashed, or the user stopped it), the bar doesn't stay forever.
        progressExpiry?.cancel()
        progressExpiry = Task {
            try? await Task.sleep(for: .seconds(10 * 60))
            guard !Task.isCancelled else { return }
            AgentControl.shared.endProgress()
        }
        return "Showing in the notch. Call show_progress again to update it, and with done: true when the work is finished."
    }

    func endProgress() {
        progressExpiry?.cancel()
        progress = nil
        if LiveActivityCenter.shared.agentProgressActive {
            withAnimation(.notchActivity) { LiveActivityCenter.shared.agentProgressActive = false }
        }
    }

    private func askUser(_ arguments: [String: Any], client: String) async throws -> String {
        let question = try string(arguments["question"], "question", max: 200)
        let options = (arguments["options"] as? [Any] ?? []).compactMap { item -> AgentQuestion.Option? in
            if let label = item as? String { return AgentQuestion.Option(label: String(label.prefix(60)), detail: "") }
            if let object = item as? [String: Any], let label = object["label"] as? String {
                return AgentQuestion.Option(label: String(label.prefix(60)), detail: String((object["description"] as? String ?? "").prefix(120)))
            }
            return nil
        }
        guard (2...4).contains(options.count) else { throw ToolError("Pass 2 to 4 options.") }
        let header = (arguments["header"] as? String).map { String($0.prefix(14)) } ?? ""
        let item = AgentQuestion(question: question, header: header, options: options,
                                 multiSelect: arguments["multiple"] as? Bool == true)
        // Most MCP apps give up on a tool call after 60 seconds (Codex, OpenCode, the MCP SDKs); the card must close
        // before that. Claude Code waits much longer.
        let provider = Self.provider(for: client)
        let wait = provider == .claude ? 110 : 55.0
        guard let answers = await AgentApprovals.shared.ask([item], client: client, provider: provider, wait: wait),
              let answer = answers[question] else {
            return "The user didn’t answer (they skipped it or it timed out after \(Int(wait)) seconds). Ask in the chat instead if you still need to know."
        }
        return "The user chose: \(answer)"
    }

    private func startTimer(_ arguments: [String: Any], client: String) throws -> String {
        guard let minutes = (arguments["minutes"] as? NSNumber)?.doubleValue, minutes >= 1, minutes <= 24 * 60 else {
            throw ToolError("Pass minutes between 1 and 1440.")
        }
        let timers = TimerController.shared
        guard timers.canAddMore else { throw ToolError("Five timers are already running; that’s the most Benek keeps.") }
        let name = (arguments["name"] as? String).map { String($0.prefix(30)) }
        timers.start(minutes: Int(minutes.rounded()), name: name)
        guard let item = timers.primary else { throw ToolError("Couldn’t start the timer.") }
        show(client: client, title: String(localized: "Timer started"),
             summary: "\(item.name) · \(Duration.seconds(item.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))") {
            TimerController.shared.remove(item.id)
        }
        return "Started “\(item.name)” for \(Int(minutes.rounded())) minutes. It shows in the notch and alerts the user when it ends."
    }

    private func addToShelf(_ arguments: [String: Any], client: String) throws -> String {
        let raw = arguments["paths"] as? [Any] ?? (arguments["path"].map { [$0] } ?? [])
        guard !raw.isEmpty, raw.count <= 20 else { throw ToolError("Pass 1 to 20 absolute file paths in paths.") }
        let urls = try raw.map { try path($0) }
        let missing = urls.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard missing.isEmpty else { throw ToolError("Not found: \(missing.map(\.path).joined(separator: ", "))") }
        let shelf = ShelfStore.shared
        let before = Set(shelf.items.map(\.id))
        shelf.add(urls: urls, announce: false)
        let added = shelf.items.filter { !before.contains($0.id) }
        show(client: client, title: String(localized: "Added to Shelf"),
             summary: urls.map(\.lastPathComponent).joined(separator: ", ")) {
            for item in added { ShelfStore.shared.remove(item) }
        }
        return "Put \(urls.count) file(s) on the shelf in the notch, where the user can drag them anywhere or AirDrop them."
    }

    private func media(_ arguments: [String: Any], client: String) throws -> String {
        let player = MediaController.shared
        let action = (arguments["action"] as? String ?? "status").lowercased()
        func nowPlaying() -> String {
            guard player.hasMedia else { return "Nothing is playing." }
            let app = player.bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
                .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
            let parts = [player.title, player.artist, player.album].filter { !$0.isEmpty }.joined(separator: " — ")
            return "\(player.isPlaying ? "Playing" : "Paused"): \(parts)" + (app.map { " (in \($0))" } ?? "")
        }
        switch action {
        case "status": return nowPlaying()
        case "play": player.play()
        case "pause": player.pause()
        case "toggle": player.togglePlayPause()
        case "next": player.next()
        case "previous": player.previous()
        default: throw ToolError("Use one of: status, play, pause, toggle, next, previous.")
        }
        return "Done. Before this: \(nowPlaying())"
    }

    // MARK: - Reading

    private func status() async -> [String: Any] {
        let stats = SystemStats.shared
        await stats.measureOnce()
        var result: [String: Any] = [
            "cpuPercent": Int((stats.cpu * 100).rounded()),
            "memory": ["usedGB": Self.gigabytes(stats.memory.used), "totalGB": Self.gigabytes(stats.memoryTotal),
                       "pressure": "\(stats.pressure)"],
            "disk": ["freeGB": Self.gigabytes(UInt64(max(0, stats.diskFree))), "totalGB": Self.gigabytes(UInt64(max(0, stats.diskTotal)))],
            "busiestApps": stats.topApps(by: .cpu, limit: 6).map {
                ["name": $0.name, "cpuPercentOfOneCore": Int($0.cpu.rounded()), "memoryMB": Int($0.memory / 1_048_576)]
            },
            "uptimeHours": Int(stats.uptime / 3600),
        ]
        let usage = AppUsageHistory.shared.ranking(since: .now.addingTimeInterval(-3600), limit: 6)
        if !usage.isEmpty {
            result["lastHour"] = usage.map { ["name": $0.name, "cpuMinutes": ($0.cpuSeconds / 60 * 10).rounded() / 10,
                                              "energyShare": ($0.energyShare * 100).rounded()] }
        }
        if let battery = BatteryMonitor.shared.state {
            result["battery"] = ["percent": battery.level, "charging": battery.isCharging, "pluggedIn": battery.isPluggedIn]
        }
        let timers = TimerController.shared.timers
        if !timers.isEmpty {
            result["timers"] = timers.map { ["name": $0.name, "minutesLeft": Int(($0.remaining(at: .now) / 60).rounded(.up)),
                                             "running": $0.isRunning] }
        }
        if let focus = FocusMonitor.shared.active { result["focus"] = focus.name }
        if MediaController.shared.hasMedia {
            result["music"] = ["title": MediaController.shared.title, "artist": MediaController.shared.artist,
                               "playing": MediaController.shared.isPlaying]
        }
        result["agentsWorking"] = AgentSessions.shared.working.map { ["agent": $0.agent.name, "project": $0.project ?? ""] }
        return result
    }

    private static func gigabytes(_ bytes: UInt64) -> Double {
        (Double(bytes) / 1_073_741_824 * 10).rounded() / 10
    }

    private func calendar(_ arguments: [String: Any]) throws -> [[String: Any]] {
        let service = CalendarService.shared
        guard service.hasAccess else {
            throw ToolError("Benek doesn’t have access to the calendar. The user can allow it in Benek’s Settings › Permissions.")
        }
        let days = min(14, max(1, (arguments["days"] as? NSNumber)?.intValue ?? 1))
        let start = Calendar.current.startOfDay(for: .now)
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return (0..<days).flatMap { offset -> [CalendarEvent] in
            guard let day = Calendar.current.date(byAdding: .day, value: offset, to: start) else { return [] }
            return service.events(on: day)
        }
        .filter { $0.end > .now }
        .prefix(60)
        .map { event in
            var item: [String: Any] = ["title": event.title, "start": formatter.string(from: event.start),
                                       "end": formatter.string(from: event.end), "allDay": event.isAllDay]
            if let location = event.location, !location.isEmpty { item["location"] = location }
            if let url = event.joinURL { item["joinLink"] = url.absoluteString }
            return item
        }
    }

    private func clipboard(_ arguments: [String: Any]) throws -> [[String: Any]] {
        guard AppSettings.shared.clipboardEnabled else { throw ToolError("Clipboard history is off in Benek.") }
        let limit = min(50, max(1, (arguments["limit"] as? NSNumber)?.intValue ?? 10))
        let formatter = ISO8601DateFormatter()
        return ClipboardHistory.shared.items.prefix(limit).map { item in
            var entry: [String: Any] = ["kind": item.kind.rawValue, "copied": formatter.string(from: item.date)]
            switch item.kind {
            case .text: entry["text"] = String((item.text ?? "").prefix(2000))
            case .files: entry["files"] = item.files ?? []
            case .image: entry["note"] = "An image"
            }
            if item.pinned { entry["pinned"] = true }
            return entry
        }
    }

    private func notifications(_ arguments: [String: Any]) throws -> [[String: Any]] {
        guard AppSettings.shared.mirrorNotifications else { throw ToolError("Notifications in the notch are off in Benek.") }
        let limit = min(50, max(1, (arguments["limit"] as? NSNumber)?.intValue ?? 15))
        let formatter = ISO8601DateFormatter()
        return NotificationMirror.shared.history.prefix(limit).map { item in
            var entry: [String: Any] = ["app": item.appName, "title": item.title, "body": item.body,
                                        "received": formatter.string(from: item.date)]
            if !item.subtitle.isEmpty { entry["subtitle"] = item.subtitle }
            return entry
        }
    }
}
