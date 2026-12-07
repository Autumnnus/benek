import SwiftUI

/// Calendar tab: month view + the selected day's agenda + weather forecast.
struct CalendarPage: View {
    @State private var service = CalendarService.shared
    @State private var month = Date.now
    @State private var selected = Date.now

    var body: some View {
        HStack(spacing: 16) {
            MonthGrid(month: $month, selected: $selected)
                .frame(width: 214)

            Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 6) {
                Text(dayTitle)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                let events = service.events(on: selected)
                if !service.hasAccess {
                    Button("Allow Calendar Access") { service.requestAccess() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer(minLength: 0)
                } else if events.isEmpty {
                    Text("No events")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                    Spacer(minLength: 0)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(events) { EventRow(event: $0, compact: false) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .id(service.revision)

            if AppSettings.shared.weatherEnabled {
                Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)
                WeatherDaysView()
                    .frame(width: 170)
            }
        }
    }

    private var dayTitle: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(selected) { return String(localized: "Today") }
        if calendar.isDateInTomorrow(selected) { return String(localized: "Tomorrow") }
        return selected.formatted(.dateTime.day().month(.wide).weekday(.wide))
    }
}

private struct MonthGrid: View {
    @Binding var month: Date
    @Binding var selected: Date
    @State private var service = CalendarService.shared

    private var calendar: Calendar { Calendar.current }

    var body: some View {
        let days = gridDays()
        let dots = service.eventDays(inMonthOf: month)
        VStack(spacing: 4) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain)
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain)
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white.opacity(0.7))

            HStack(spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 1) {
                ForEach(days.indices, id: \.self) { index in
                    if let day = days[index] {
                        DayCell(date: day, selected: calendar.isDate(day, inSameDayAs: selected),
                                dots: dots[calendar.component(.day, from: day)] ?? []) {
                            selected = day
                        }
                    } else {
                        Color.clear.frame(height: 15)
                    }
                }
            }
        }
        .id(service.revision)
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    private func gridDays() -> [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: leading)
        for offset in 0..<count {
            days.append(calendar.date(byAdding: .day, value: offset, to: interval.start))
        }
        return days
    }

    private func shift(_ value: Int) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            month = calendar.date(byAdding: .month, value: value, to: month) ?? month
        }
    }
}

private struct DayCell: View {
    let date: Date
    let selected: Bool
    let dots: [Color]
    let action: () -> Void

    var body: some View {
        let today = Calendar.current.isDateInToday(date)
        Button(action: action) {
            VStack(spacing: 1) {
                Text("\(Calendar.current.component(.day, from: date))")
                    .font(.system(size: 10, weight: today || selected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(today ? .white : (selected ? .black : .white.opacity(0.85)))
                    .frame(width: 19, height: 15)
                    .background(
                        Capsule().fill(today ? Color.red : (selected ? Color.white : Color.clear))
                    )
                HStack(spacing: 1.5) {
                    ForEach(dots.indices, id: \.self) { index in
                        Circle().fill(dots[index]).frame(width: 2.5, height: 2.5)
                    }
                }
                .frame(height: 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
