import Foundation

/// Live weather via Open-Meteo (free, no API key): geocodes the location,
/// then fetches current conditions + today's range.
enum Weather {
    static func current(location: String) async -> String? {
        guard let geo = await geocode(location) else { return nil }

        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            .init(name: "latitude", value: "\(geo.lat)"),
            .init(name: "longitude", value: "\(geo.lon)"),
            .init(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "temperature_unit", value: "fahrenheit"),
            .init(name: "wind_speed_unit", value: "mph"),
            .init(name: "forecast_days", value: "1"),
            .init(name: "timezone", value: "auto"),
        ]
        struct Response: Codable {
            struct Current: Codable {
                let temperature_2m: Double
                let apparent_temperature: Double
                let relative_humidity_2m: Double
                let weather_code: Int
                let wind_speed_10m: Double
            }
            struct Daily: Codable {
                let temperature_2m_max: [Double]
                let temperature_2m_min: [Double]
                let precipitation_probability_max: [Int]
            }
            let current: Current
            let daily: Daily
        }
        guard let (data, _) = try? await URLSession.shared.data(from: components.url!),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return nil }

        let c = response.current
        let d = response.daily
        let condition = conditionNames[c.weather_code] ?? "unknown conditions"
        return """
        Live weather for \(geo.name) right now: \(Int(c.temperature_2m.rounded()))°F \
        (feels like \(Int(c.apparent_temperature.rounded()))°F), \(condition), \
        humidity \(Int(c.relative_humidity_2m))%, wind \(Int(c.wind_speed_10m.rounded())) mph. \
        Today: high \(Int(d.temperature_2m_max[0].rounded()))°F, low \(Int(d.temperature_2m_min[0].rounded()))°F, \
        precipitation chance \(d.precipitation_probability_max[0])%.
        """
    }

    private struct Geo { let name: String; let lat: Double; let lon: Double }

    private static func geocode(_ location: String) async -> Geo? {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [.init(name: "name", value: location), .init(name: "count", value: "1")]
        struct Response: Codable {
            struct Place: Codable {
                let name: String
                let latitude: Double
                let longitude: Double
                let admin1: String?
                let country: String?
            }
            let results: [Place]?
        }
        guard let (data, _) = try? await URLSession.shared.data(from: components.url!),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              let place = response.results?.first else { return nil }
        let region = [place.admin1, place.country].compactMap { $0 }.joined(separator: ", ")
        return Geo(name: region.isEmpty ? place.name : "\(place.name), \(region)",
                   lat: place.latitude, lon: place.longitude)
    }

    private static let conditionNames: [Int: String] = [
        0: "clear sky", 1: "mainly clear", 2: "partly cloudy", 3: "overcast",
        45: "fog", 48: "depositing rime fog",
        51: "light drizzle", 53: "drizzle", 55: "dense drizzle",
        61: "light rain", 63: "rain", 65: "heavy rain",
        66: "freezing rain", 67: "heavy freezing rain",
        71: "light snow", 73: "snow", 75: "heavy snow", 77: "snow grains",
        80: "light rain showers", 81: "rain showers", 82: "violent rain showers",
        85: "snow showers", 86: "heavy snow showers",
        95: "thunderstorm", 96: "thunderstorm with hail", 99: "thunderstorm with heavy hail",
    ]
}
