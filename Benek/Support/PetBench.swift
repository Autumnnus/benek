import AppKit
import Darwin

/// `--pet-bench <folder> [scenario…]`: measures the CPU load of the pet and its related windows,
/// writes the result to `report.txt`. Scenarios: `settings` (Settings › Pet on / off),
/// `importer` (Add Pet window open / closed), `pet` (pet sleeping, sitting, walking).
/// The rest of the app (notch, music…) is not started; only these parts are measured.
enum PetBench {
    static func run(output: URL, scenarios: [String]) {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let wanted = scenarios.isEmpty ? ["settings", "importer", "pet"] : scenarios
        var report = ""
        func note(_ label: String, _ percent: Double) {
            let line = String(format: "%-46@ %% %5.1f", label as NSString, percent)
            report += line + "\n"
            print(line)
        }
        note("idle (nothing open)", measure(3))

        if wanted.contains("settings") {
            SettingsWindowController.shared.show(page: .pets)
            pump(1.5)
            note("Settings › Pet on", measure(6))
            settingsWindow?.miniaturize(nil)
            pump(1.5)
            note("Settings minimized", measure(5))
            settingsWindow?.deminiaturize(nil)
            pump(1.5)
            settingsWindow?.close()
            pump(1)
            note("Settings closed", measure(6))
        }

        if wanted.contains("importer") {
            let folder = DesktopPet.shared.available.lazy.compactMap { PetLibrary.folder(of: $0) }.first
            if let folder, let draft = try? PetDraft(manifestFolder: folder, editing: true) {
                PetImporterWindow.shared.open(draft)
                pump(1.5)
                note("Add Pet window open", measure(6))
                NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }.forEach { $0.close() }
                pump(1)
                note("Add Pet window closed", measure(6))
            } else {
                report += "Add Pet: no packs in the library, skipped\n"
            }
        }

        if wanted.contains("pet") {
            DesktopPet.benchmark { label, seconds in note(label, measure(seconds)) }
        }

        if wanted.contains("raid") {
            // While a raid runs (pet + enemies + stage window).
            let settings = AppSettings.shared
            let wasEvents = settings.petEventsEnabled, wasRaids = settings.petRaidsEnabled
            settings.petEventsEnabled = true
            settings.petRaidsEnabled = true
            let pet = DesktopPet.shared
            pet.ignoresIdle = true
            pet.keepsSpotsInMemory = true
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            pet.setEnabled(true)
            pump(2.5)
            note("before the raid (pet standing)", measure(5))
            pet.startRaid()
            pump(3)
            note("during the raid", measure(18))
            pet.endRaid()
            pump(1.5)
            note("after the raid (stage closed)", measure(6))
            settings.petEventsEnabled = wasEvents
            settings.petRaidsEnabled = wasRaids
            pet.pointerOverride = nil
            pet.setEnabled(false)
        }

        if wanted.contains("events") {
            // While short events run (pet + stage window).
            let settings = AppSettings.shared
            let wasEvents = settings.petEventsEnabled, wasFound = settings.petFoundToys, wasToy = settings.petFetchToy
            settings.petEventsEnabled = true
            let pet = DesktopPet.shared
            pet.ignoresIdle = true
            pet.keepsSpotsInMemory = true
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            pet.setEnabled(true)
            pump(2.5)
            note("before the event (pet standing)", measure(4))
            let runs: [(String, PetEventKind, Double)] = [
                ("bug hunt", .bugHunt, 9), ("treasure", .treasure, 4), ("star shower", .stars, 10), ("duel", .duel, 9), ("thief", .thief, 4.5),
                ("butterfly", .butterfly, 12), ("fireflies", .fireflies, 12), ("collecting game", .collect, 6),
            ]
            for (name, kind, seconds) in runs {
                pet.startEncounter(kind)
                pump(0.8)
                note("during \(name)", measure(seconds))
                pet.endEvent()
                pump(1.2)
            }
            pet.pointerOverride = CGPoint(x: pet.x + 240, y: pet.y + 20)
            pet.startTag()
            pump(0.5)
            note("during tag", measure(6))
            pet.endGame(quietly: true)
            pet.pointerOverride = CGPoint(x: -4000, y: -4000)
            pump(1.5)
            note("after the events (pet standing)", measure(6))
            settings.petEventsEnabled = wasEvents
            settings.petFoundToys = wasFound
            settings.petFetchToy = wasToy
            pet.pointerOverride = nil
            pet.setEnabled(false)
        }

        try? report.write(to: output.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
    }

    private static var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.title == "Benek" && $0.styleMask.contains(.titled) }
    }

    /// The CPU time this process has used so far (all threads).
    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
            + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
    }

    /// Waits for `seconds` while dispatching events; the percentage of one core used in that time.
    static func measure(_ seconds: TimeInterval) -> Double {
        let cpu = cpuSeconds(), wall = ProcessInfo.processInfo.systemUptime
        pump(seconds)
        return (cpuSeconds() - cpu) / (ProcessInfo.processInfo.systemUptime - wall) * 100
    }

    static func pump(_ seconds: TimeInterval) {
        let until = Date.now.addingTimeInterval(seconds)
        while Date.now < until {
            if let event = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
        }
    }
}
