import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if PreviewRenderer.runIfRequested() {
            NSApp.terminate(nil)
            return
        }
        InstallLocation.checkAtLaunch()
        // Records the language this run started with, so Settings can tell when a restart is needed.
        _ = AppLanguage.atLaunch
        CrashReporter.start()
        let settings = AppSettings.shared
        NotchManager.shared.start()
        MediaController.shared.start()
        BatteryMonitor.shared.start()
        HUDController.shared.start()
        CalendarService.shared.start()
        WeatherService.shared.start()
        SystemEventsMonitor.shared.start()
        PrivacyMonitor.shared.start()
        FocusMonitor.shared.start()
        NotificationMirror.shared.start()
        MicrophoneMute.shared.start()
        ClipboardHistory.shared.start()
        RemindersService.shared.start()
        DiskMonitor.shared.start()
        BreakReminders.shared.start()
        AppAudioMixer.shared.start()
        SpaceMonitor.shared.start()
        MeetingMonitor.shared.start()
        KeystrokeOverlay.shared.refresh()
        if settings.petEnabled { DesktopPet.shared.setEnabled(true) }
        SystemStats.shared.reschedule()
        AppUsageHistory.shared.reschedule()
        if settings.aiEnabled { AIUsageService.shared.start() }
        // Agent hooks and MCP entries installed under the old name are refreshed (does nothing if there are none).
        AgentHookInstaller.migrateLegacy()
        Task { await AgentConnector.migrateLegacy() }
        if settings.agentApprovalsEnabled { AgentApprovals.shared.start() }
        // Listens even while closed: if an AI tool connects, the notch can ask for permission.
        AgentControl.shared.start()
        if settings.externalBrightness { ExternalBrightness.shared.start() }
        // The folder and Bluetooth watchers ask for permission the first time they start: don't ask before onboarding is finished.
        if !OnboardingWindowController.shouldShowAtLaunch { PromptingMonitors.startEnabled() }
        UpdateChecker.shared.start()
        Changelog.checkAtLaunch()

        if OnboardingWindowController.shouldShowAtLaunch {
            // Let the notch windows settle first, then the guide.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { OnboardingWindowController.shared.show(resume: true) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        OnboardingWindowController.shared.isTerminating = true
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        KeepAwake.shared.stop()
        AppAudioMixer.shared.stop()
        KeyboardCleaner.shared.stop()
        MicrophoneMute.shared.restoreOnQuit()
        ExternalBrightness.shared.restore()
        if AppSettings.shared.systemStatsEnabled { AppUsageHistory.shared.save() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }
}
