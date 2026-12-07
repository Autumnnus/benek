import SwiftUI

/// Right column of the home page: date + weather + upcoming events (tap the weather badge for the forecast).
struct CalendarWidget: View {
    @State private var service = CalendarService.shared
    @State private var settings = AppSettings.shared
    @State private var showForecast = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                TimelineView(.everyMinute) { context in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(context.date.formatted(.dateTime.day()))
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(context.date.formatted(.dateTime.weekday(.wide)).uppercased(with: Locale.current))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.red)
                            Text(context.date.formatted(.dateTime.month(.wide)))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { CalendarService.openCalendarApp() }
                    .help("Open Calendar")
                }
                Spacer(minLength: 0)
                if settings.weatherEnabled {
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showForecast.toggle() }
                    } label: {
                        WeatherBadge()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(.white.opacity(showForecast ? 0.12 : 0)))
                    }
                    .buttonStyle(.plain)
                    .help("Weather details")
                }
            }

            ZStack(alignment: .topLeading) {
                if showForecast {
                    WeatherForecastView()
                        .transition(.blurFade)
                } else {
                    eventsList
                        .transition(.blurFade)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var eventsList: some View {
        if !service.hasAccess {
            Button {
                service.requestAccess()
            } label: {
                Label("Allow Calendar Access", systemImage: "calendar.badge.plus")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.85))
        } else if service.events.isEmpty {
            VStack {
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green.opacity(0.8))
                    Text("No upcoming events")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 0)
            }
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(service.events) { event in
                        EventRow(event: event)
                    }
                }
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
    }
}

struct EventRow: View {
    let event: CalendarEvent
    var compact = true

    private var timeText: String {
        if event.isAllDay { return String(localized: "All day") }
        let calendar = Calendar.current
        let time = event.start.formatted(date: .omitted, time: .shortened)
        if event.isOngoing { return String(localized: "Now · until \(event.end.formatted(date: .omitted, time: .shortened))") }
        if compact, calendar.isDateInTomorrow(event.start) { return String(localized: "Tomorrow \(time)") }
        return "\(time) – \(event.end.formatted(date: .omitted, time: .shortened))"
    }

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(event.color)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(event.isOngoing ? event.color : .white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let url = event.joinURL, event.end > .now, event.start.timeIntervalSinceNow < 30 * 60 {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Text("Join")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 20)
                        .background(Capsule().fill(Color.green.opacity(0.85)))
                }
                .buttonStyle(.plain)
                .help(url.host() ?? String(localized: "Join meeting"))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { CalendarService.openCalendarApp() }
    }
}
