import CoreLocation
import Observation
import OSLog
import SwiftUI

/// Weather via Open-Meteo (free, keyless). Location: Location Services or the city in settings.
@Observable
final class WeatherService: NSObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    struct Day: Identifiable, Equatable {
        var id: Date { date }
        let date: Date
        let code: Int
        let high: Double
        let low: Double
        let rainChance: Int?
    }

    struct Hour: Identifiable, Equatable {
        var id: Date { date }
        let date: Date
        let code: Int
        let temperature: Double
        let isDay: Bool
    }

    struct Snapshot: Equatable {
        let temperature: Double
        let feelsLike: Double
        let code: Int
        let isDay: Bool
        let humidity: Int
        let wind: Double
        let days: [Day]
        let hours: [Hour]
        let updated: Date
    }

    private(set) var snapshot: Snapshot?
    private(set) var placeName: String?
    private(set) var locationStatus: CLAuthorizationStatus = .notDetermined
    private(set) var lastError: String?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var coordinate: CLLocationCoordinate2D?
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private let logger = Logger(subsystem: AppIdentity.subsystem, category: "weather")

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationStatus = manager.authorizationStatus
    }

    func start() {
        guard AppSettings.shared.weatherEnabled else { return }
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        guard AppSettings.shared.weatherEnabled else { return }
        let city = AppSettings.shared.weatherCity.trimmingCharacters(in: .whitespaces)
        if !city.isEmpty {
            Task { await resolveCity(city) }
            return
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorized, .authorizedAlways:
            manager.requestLocation()
        default:
            lastError = String(localized: "No location access. Enter a city in Settings.")
        }
    }

    /// Sample data for the preview rendering.
    func loadPreviewSnapshot() {
        let now = Date.now
        let hours = (0..<12).map { Hour(date: now.addingTimeInterval(Double($0) * 3600), code: [0, 1, 2, 3, 61][$0 % 5],
                                        temperature: 18 + Double($0 % 4), isDay: true) }
        let days = (0..<6).map { Day(date: Calendar.current.date(byAdding: .day, value: $0, to: now)!,
                                     code: [0, 2, 61, 3, 0, 71][$0], high: 22 - Double($0), low: 12 - Double($0) / 2,
                                     rainChance: 20) }
        snapshot = Snapshot(temperature: 19, feelsLike: 18, code: 1, isDay: true, humidity: 62, wind: 11,
                            days: days, hours: hours, updated: now)
        placeName = PreviewSample.text("Istanbul", tr: "İstanbul")
    }

    // MARK: - Location

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.locationStatus = status
            if status == .authorized || status == .authorizedAlways, AppSettings.shared.weatherCity.isEmpty {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.coordinate = location.coordinate
            await self.fetch(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
            if let place = try? await CLGeocoder().reverseGeocodeLocation(location).first {
                self.placeName = place.locality ?? place.administrativeArea ?? place.country
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.lastError = message }
    }

    private func resolveCity(_ city: String) async {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1"),
                                 URLQueryItem(name: "language", value: "tr")]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let result = try? JSONDecoder().decode(GeocodingResponse.self, from: data).results?.first else {
            lastError = String(localized: "City not found: \(city)")
            return
        }
        placeName = result.name
        await fetch(latitude: result.latitude, longitude: result.longitude)
    }

    // MARK: - Weather

    private func fetch(latitude: Double, longitude: Double) async {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,relative_humidity_2m,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "6"),
        ]
        guard let url = components.url else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let response = try JSONDecoder().decode(ForecastResponse.self, from: data)
            snapshot = response.snapshot()
            lastError = nil
            logger.info("weather updated")
        } catch {
            lastError = String(localized: "Couldn’t load the weather")
            logger.error("weather failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Parsing

    private struct GeocodingResponse: Decodable {
        struct Result: Decodable { let name: String; let latitude: Double; let longitude: Double }
        let results: [Result]?
    }

    private struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let weather_code: Int
            let is_day: Int
            let relative_humidity_2m: Int
            let wind_speed_10m: Double
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double]
            let weather_code: [Int]
            let is_day: [Int]
        }
        struct Daily: Decodable {
            let time: [String]
            let weather_code: [Int]
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
            let precipitation_probability_max: [Int?]?
        }
        let utc_offset_seconds: Int
        let current: Current
        let hourly: Hourly
        let daily: Daily

        func snapshot() -> Snapshot {
            let zone = TimeZone(secondsFromGMT: utc_offset_seconds) ?? .current
            let hourFormat = DateFormatter()
            hourFormat.dateFormat = "yyyy-MM-dd'T'HH:mm"
            hourFormat.timeZone = zone
            let dayFormat = DateFormatter()
            dayFormat.dateFormat = "yyyy-MM-dd"
            dayFormat.timeZone = zone
            let now = Date.now
            let hours = hourly.time.indices.compactMap { i -> Hour? in
                guard let date = hourFormat.date(from: hourly.time[i]), date > now.addingTimeInterval(-3600) else { return nil }
                return Hour(date: date, code: hourly.weather_code[i], temperature: hourly.temperature_2m[i], isDay: hourly.is_day[i] == 1)
            }
            let days = daily.time.indices.compactMap { i -> Day? in
                guard let date = dayFormat.date(from: daily.time[i]) else { return nil }
                return Day(date: date, code: daily.weather_code[i], high: daily.temperature_2m_max[i],
                           low: daily.temperature_2m_min[i], rainChance: daily.precipitation_probability_max?[i] ?? nil)
            }
            return Snapshot(temperature: current.temperature_2m, feelsLike: current.apparent_temperature,
                            code: current.weather_code, isDay: current.is_day == 1,
                            humidity: current.relative_humidity_2m, wind: current.wind_speed_10m,
                            days: days, hours: Array(hours.prefix(12)), updated: now)
        }
    }
}

/// WMO weather codes → SF Symbol and localized description.
enum WeatherCode {
    static func symbol(_ code: Int, isDay: Bool = true) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55, 56, 57: "cloud.drizzle.fill"
        case 61, 63, 66, 80, 81: "cloud.rain.fill"
        case 65, 67, 82: "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 95: "cloud.bolt.rain.fill"
        case 96, 99: "cloud.bolt.fill"
        default: "cloud.fill"
        }
    }

    static func description(_ code: Int) -> String {
        switch code {
        case 0: String(localized: "weather.clear", defaultValue: "Clear")
        case 1: String(localized: "Mostly Clear")
        case 2: String(localized: "Partly Cloudy")
        case 3: String(localized: "Overcast")
        case 45, 48: String(localized: "Foggy")
        case 51, 53, 55: String(localized: "Drizzle")
        case 56, 57: String(localized: "Freezing Drizzle")
        case 61: String(localized: "Light Rain")
        case 63: String(localized: "Rain")
        case 65: String(localized: "Heavy Rain")
        case 66, 67: String(localized: "Freezing Rain")
        case 71: String(localized: "Light Snow")
        case 73: String(localized: "Snow")
        case 75: String(localized: "Heavy Snow")
        case 77: String(localized: "Snow Grains")
        case 80, 81: String(localized: "Showers")
        case 82: String(localized: "Heavy Showers")
        case 85, 86: String(localized: "Snow Showers")
        case 95: String(localized: "Thunderstorms")
        case 96, 99: String(localized: "Thunderstorms with Hail")
        default: String(localized: "Cloudy")
        }
    }

    /// Multicolor palette matching the symbol.
    static func colors(_ code: Int, isDay: Bool = true) -> [Color] {
        switch code {
        case 0: isDay ? [.yellow, .orange] : [.white, .yellow]
        case 1, 2: isDay ? [.white, .yellow] : [.white, .yellow]
        case 61...67, 80...82, 51...57: [.white, .cyan]
        case 71...77, 85, 86: [.white, .white]
        case 95...99: [.white, .yellow]
        default: [.white, .white.opacity(0.7)]
        }
    }
}
