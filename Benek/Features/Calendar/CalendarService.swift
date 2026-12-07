import EventKit
import SwiftUI
import Observation

struct CalendarEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color
    let location: String?
    /// If there is a Zoom / Meet / Teams / FaceTime link.
    let joinURL: URL?

    var isOngoing: Bool { start <= .now && end > .now }
}

@Observable
final class CalendarService {
    static let shared = CalendarService()

    private(set) var events: [CalendarEvent] = []
    private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    /// An upcoming or just-started event; shown as a live activity.
    private(set) var upcoming: CalendarEvent?
    /// The month view redraws whenever this changes.
    private(set) var revision = 0

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var dismissedEventID: String?

    var hasAccess: Bool { status == .fullAccess }

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func requestAccess() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            status = EKEventStore.authorizationStatus(for: .event)
            refresh()
        }
    }

    func refresh() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard hasAccess else {
            events = []
            setUpcoming(nil)
            return
        }
        let now = Date.now
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now
        let fetched = fetch(from: calendar.startOfDay(for: now), to: end)
        events = Array(fetched
            .filter { $0.end > now }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
            .prefix(8))
        revision &+= 1
        updateUpcoming(from: fetched)
    }

    /// Events of a given day (Calendar tab).
    func events(on day: Date) -> [CalendarEvent] {
        guard hasAccess else { return [] }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return fetch(from: start, to: end).sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
    }

    /// Days with events, for the dots in the month view (day of month → colors).
    func eventDays(inMonthOf date: Date) -> [Int: [Color]] {
        guard hasAccess else { return [:] }
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return [:] }
        var result: [Int: [Color]] = [:]
        for event in fetch(from: interval.start, to: interval.end) {
            var day = max(event.start, interval.start)
            while day < min(event.end, interval.end) {
                let index = calendar.component(.day, from: day)
                if (result[index]?.count ?? 0) < 3 { result[index, default: []].append(event.color) }
                guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)) else { break }
                day = next
            }
        }
        return result
    }

    /// Sample events for the preview render.
    func loadPreviewEvents() {
        let now = Date.now
        let sample = [
            CalendarEvent(id: "1", title: PreviewSample.text("Design review", tr: "Tasarım toplantısı"), start: now.addingTimeInterval(7 * 60),
                          end: now.addingTimeInterval(37 * 60), isAllDay: false, color: .blue, location: nil,
                          joinURL: URL(string: "https://meet.google.com/abc-defg-hij")),
            CalendarEvent(id: "2", title: "Spor salonu", start: now.addingTimeInterval(3 * 3600),
                          end: now.addingTimeInterval(4 * 3600), isAllDay: false, color: .green, location: nil, joinURL: nil),
        ]
        status = .fullAccess
        events = sample
        upcoming = sample[0]
        LiveActivityCenter.shared.eventActive = true
    }

    func dismissUpcoming() {
        dismissedEventID = upcoming?.id
        setUpcoming(nil)
    }

    // MARK: - Private

    private func fetch(from start: Date, to end: Date) -> [CalendarEvent] {
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard event.status != .canceled else { return nil }
            if let participant = event.attendees?.first(where: { $0.isCurrentUser }), participant.participantStatus == .declined {
                return nil
            }
            return CalendarEvent(id: (event.eventIdentifier ?? UUID().uuidString) + "\(event.startDate.timeIntervalSince1970)",
                                 title: event.title ?? String(localized: "Event"),
                                 start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                                 color: Color(cgColor: event.calendar.cgColor),
                                 location: event.location,
                                 joinURL: Self.meetingURL(in: [event.url?.absoluteString, event.location, event.notes]))
        }
    }

    private func updateUpcoming(from events: [CalendarEvent]) {
        guard AppSettings.shared.eventActivity else { setUpcoming(nil); return }
        let now = Date.now
        let lead = TimeInterval(AppSettings.shared.eventLeadMinutes * 60)
        let candidate = events
            .filter { !$0.isAllDay && $0.id != dismissedEventID }
            .filter { $0.start > now ? $0.start.timeIntervalSince(now) <= lead : now.timeIntervalSince($0.start) < 10 * 60 && $0.end > now }
            .min { $0.start < $1.start }
        setUpcoming(candidate)
    }

    private func setUpcoming(_ event: CalendarEvent?) {
        guard event != upcoming else { return }
        let wasNil = upcoming == nil
        withAnimation(.notchActivity) {
            upcoming = event
            LiveActivityCenter.shared.eventActive = event != nil
        }
        if event != nil && wasNil { Haptics.tap(.levelChange) }
    }

    /// Adds a one-hour event to the default calendar (from a notification's date). False without calendar access.
    func addEvent(title: String, start: Date, notes: String?) -> Bool {
        guard hasAccess, let calendar = store.defaultCalendarForNewEvents else { return false }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.startDate = start
        event.endDate = start.addingTimeInterval(3600)
        event.notes = notes
        do {
            try store.save(event, span: .thisEvent)
            return true
        } catch {
            return false
        }
    }

    /// Opens the Calendar app.
    static func openCalendarApp() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    private static let meetingPattern = try! NSRegularExpression(
        pattern: #"https?://[^\s<>"]*(zoom\.us/(j|my|w)/|meet\.google\.com/|teams\.microsoft\.com/l/meetup-join|teams\.live\.com/meet|facetime\.apple\.com/join|webex\.com/|whereby\.com/)[^\s<>"]*"#,
        options: .caseInsensitive)

    static func meetingURL(in fields: [String?]) -> URL? {
        for field in fields.compactMap({ $0 }) {
            let range = NSRange(field.startIndex..., in: field)
            if let match = meetingPattern.firstMatch(in: field, range: range), let r = Range(match.range, in: field) {
                return URL(string: String(field[r]))
            }
        }
        return nil
    }
}
