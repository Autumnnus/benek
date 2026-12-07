import SwiftUI

/// Small weather badge: icon + temperature.
struct WeatherBadge: View {
    @State private var weather = WeatherService.shared

    var body: some View {
        if let snapshot = weather.snapshot {
            HStack(spacing: 4) {
                Image(systemName: WeatherCode.symbol(snapshot.code, isDay: snapshot.isDay))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(WeatherCode.colors(snapshot.code, isDay: snapshot.isDay)[0],
                                     WeatherCode.colors(snapshot.code, isDay: snapshot.isDay)[1])
                    .font(.system(size: 15))
                Text("\(Int(snapshot.temperature.rounded()))°")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
    }
}

/// Hourly and daily forecast; opens when the weather badge is tapped in the calendar column.
struct WeatherForecastView: View {
    @State private var weather = WeatherService.shared

    var body: some View {
        if let snapshot = weather.snapshot {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(WeatherCode.description(snapshot.code))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    if let place = weather.placeName {
                        Label(place, systemImage: "location.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(snapshot.hours.prefix(5)) { hour in
                        VStack(spacing: 4) {
                            Text(hour.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted))))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.5))
                            Image(systemName: WeatherCode.symbol(hour.code, isDay: hour.isDay))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 12))
                                .frame(height: 14)
                            Text("\(Int(hour.temperature.rounded()))°")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                Divider().overlay(.white.opacity(0.08))
                HStack(spacing: 10) {
                    Label("\(Int(snapshot.feelsLike.rounded()))°", systemImage: "thermometer.medium")
                    Label(String(format: String(localized: "%lld%%"), snapshot.humidity), systemImage: "humidity.fill")
                    Label("\(Int(snapshot.wind.rounded())) km/h", systemImage: "wind")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .labelStyle(CompactLabelStyle())
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "cloud.sun").font(.system(size: 20))
                Text(weather.lastError ?? String(localized: "Loading weather…"))
                    .font(.system(size: 10.5, weight: .medium))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white.opacity(0.5))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Five-day forecast rows (in the Calendar tab).
struct WeatherDaysView: View {
    @State private var weather = WeatherService.shared

    var body: some View {
        if let snapshot = weather.snapshot {
            let lowest = snapshot.days.map(\.low).min() ?? 0
            let highest = snapshot.days.map(\.high).max() ?? 1
            VStack(spacing: 5) {
                ForEach(snapshot.days.prefix(5)) { day in
                    HStack(spacing: 6) {
                        Text(Calendar.current.isDateInToday(day.date) ? String(localized: "weather.forecast.today", defaultValue: "Today", comment: "Open notch Home tab weather forecast: label for today’s row; the other rows show abbreviated weekday names (Mon, Tue). Column is 38 pt wide: use the shortest natural form, an abbreviation is fine.") : day.date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 38, alignment: .leading)
                        Image(systemName: WeatherCode.symbol(day.code))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 11))
                            .frame(width: 16)
                        Text("\(Int(day.low.rounded()))°")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.5))
                            .frame(width: 24, alignment: .trailing)
                        TemperatureRange(low: day.low, high: day.high, lowest: lowest, highest: highest)
                            .frame(height: 4)
                        Text("\(Int(day.high.rounded()))°")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 24, alignment: .leading)
                    }
                }
            }
        }
    }
}

private struct TemperatureRange: View {
    let low: Double, high: Double, lowest: Double, highest: Double

    var body: some View {
        GeometryReader { proxy in
            let span = max(highest - lowest, 1)
            let start = (low - lowest) / span, end = (high - lowest) / span
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.1))
                Capsule()
                    .fill(LinearGradient(colors: [.cyan, .yellow, .orange], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, proxy.size.width * (end - start)))
                    .offset(x: proxy.size.width * start)
            }
        }
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}
