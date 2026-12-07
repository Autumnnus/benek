import EventKit
import SwiftUI
import Observation

nonisolated struct ReminderItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let due: Date?
        /// Whether the due time is also specified (not only the day).
    let hasTime: Bool
    let color: Color
    let listName: String

    var isOverdue: Bool {
        guard let due else { return false }
        return hasTime ? due < .now : due < Calendar.current.startOfDay(for: .now)
    }
}

/// Incomplete reminders (EventKit). Listed on the Notes tab, checked off, added.
@Observable
final class RemindersService {
    static let shared = RemindersService()

    private(set) var items: [ReminderItem] = []
    private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .reminder)
        /// Those marked complete and waiting to leave the list (for a short confirmation animation).
    private(set) var completing: Set<String> = []

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    private let limit = 40

    var hasAccess: Bool { status == .fullAccess }

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func requestAccess() {
        Task {
            _ = try? await store.requestFullAccessToReminders()
            status = EKEventStore.authorizationStatus(for: .reminder)
            refresh()
        }
    }

    func refresh() {
        status = EKEventStore.authorizationStatus(for: .reminder)
        guard hasAccess else {
            items = []
            return
        }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let limit = limit
        store.fetchReminders(matching: predicate) { reminders in
            let mapped = Self.sorted((reminders ?? []).map(Self.item(from:))).prefix(limit)
            Task { @MainActor in RemindersService.shared.items = Array(mapped) }
        }
    }

    func complete(_ item: ReminderItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do {
            try store.save(reminder, commit: true)
        } catch {
            return
        }
        completing.insert(item.id)
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                items.removeAll { $0.id == item.id }
                completing.remove(item.id)
            }
        }
    }

        /// Adds to the default list with no due date.
    func add(_ title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let calendar = store.defaultCalendarForNewReminders() else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = calendar
        try? store.save(reminder, commit: true)
        refresh()
    }

    func openApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

        // MARK: - Conversion

    private nonisolated static func item(from reminder: EKReminder) -> ReminderItem {
        let components = reminder.dueDateComponents
        let hasTime = components?.hour != nil
        return ReminderItem(id: reminder.calendarItemIdentifier,
                            title: reminder.title ?? "",
                            due: components.flatMap { Calendar.current.date(from: $0) },
                            hasTime: hasTime,
                            color: Color(cgColor: reminder.calendar?.cgColor ?? CGColor(gray: 0.6, alpha: 1)),
                            listName: reminder.calendar?.title ?? "")
    }

        /// Dated ones first (overdue at the top), undated ones after.
    private nonisolated static func sorted(_ items: [ReminderItem]) -> [ReminderItem] {
        items.sorted { a, b in
            switch (a.due, b.due) {
            case let (x?, y?): x < y
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): a.title.localizedCompare(b.title) == .orderedAscending
            }
        }
    }

    func loadPreview() {
        status = .fullAccess
        let today = Calendar.current.startOfDay(for: .now)
        items = [
            ReminderItem(id: "1", title: PreviewSample.text("Pay the bill", tr: "Faturayı öde"), due: today.addingTimeInterval(-86_400), hasTime: false,
                         color: .red, listName: PreviewSample.text("Personal", tr: "Kişisel")),
            ReminderItem(id: "2", title: PreviewSample.text("Prepare for the design review", tr: "Tasarım incelemesine hazırlan"), due: today.addingTimeInterval(14 * 3600),
                         hasTime: true, color: .blue, listName: PreviewSample.text("Work", tr: "İş")),
            ReminderItem(id: "3", title: PreviewSample.text("Milk, bread, eggs", tr: "Süt, ekmek, yumurta"), due: nil, hasTime: false, color: .orange,
                         listName: PreviewSample.text("Groceries", tr: "Alışveriş")),
        ]
    }
}
