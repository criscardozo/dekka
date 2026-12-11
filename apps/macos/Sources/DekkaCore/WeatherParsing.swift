import Foundation

/// Open-Meteo (https://open-meteo.com): free, no API key.
public enum OpenMeteo {
    public static func forecastURL(latitude: Double, longitude: Double) -> URL {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(latitude)),
            .init(name: "longitude", value: String(longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "1"),
        ]
        return c.url!
    }

    public static func geocodingURL(place: String) -> URL {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [
            .init(name: "name", value: place),
            .init(name: "count", value: "1"),
            .init(name: "language", value: "es"),
        ]
        return c.url!
    }

    struct Forecast: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let weather_code: Int
            let is_day: Int?
        }
        struct Daily: Decodable {
            let temperature_2m_max: [Double?]?
            let temperature_2m_min: [Double?]?
        }
        let current: Current
        let daily: Daily?
    }

    struct Geocoding: Decodable {
        struct Result: Decodable {
            let name: String
            let latitude: Double
            let longitude: Double
        }
        let results: [Result]?
    }

    public static func parseForecast(_ data: Data, place: String, now: Int64) throws -> WeatherInfo {
        let f = try JSONDecoder().decode(Forecast.self, from: data)
        let isDay = (f.current.is_day ?? 1) == 1
        let (description, icon) = describe(code: f.current.weather_code, isDay: isDay)
        return WeatherInfo(
            place: place,
            temperature: f.current.temperature_2m,
            apparent: f.current.apparent_temperature,
            high: f.daily?.temperature_2m_max?.first ?? nil,
            low: f.daily?.temperature_2m_min?.first ?? nil,
            code: f.current.weather_code,
            isDay: isDay,
            description: description,
            icon: icon,
            updatedAt: now
        )
    }

    public static func parseGeocoding(_ data: Data) throws -> (name: String, latitude: Double, longitude: Double)? {
        let g = try JSONDecoder().decode(Geocoding.self, from: data)
        return g.results?.first.map { ($0.name, $0.latitude, $0.longitude) }
    }

    /// WMO weather interpretation codes, as documented by Open-Meteo.
    public static func describe(code: Int, isDay: Bool) -> (String, String) {
        switch code {
        case 0: return ("Despejado", isDay ? "☀️" : "🌙")
        case 1: return ("Mayormente despejado", isDay ? "🌤️" : "🌙")
        case 2: return ("Parcialmente nublado", "⛅️")
        case 3: return ("Nublado", "☁️")
        case 45, 48: return ("Niebla", "🌫️")
        case 51, 53, 55: return ("Llovizna", "🌦️")
        case 56, 57: return ("Llovizna helada", "🌧️")
        case 61, 63: return ("Lluvia", "🌧️")
        case 65: return ("Lluvia fuerte", "🌧️")
        case 66, 67: return ("Lluvia helada", "🌧️")
        case 71, 73, 75, 77: return ("Nieve", "🌨️")
        case 80, 81: return ("Chaparrones", "🌦️")
        case 82: return ("Chaparrones fuertes", "⛈️")
        case 85, 86: return ("Chaparrones de nieve", "🌨️")
        case 95: return ("Tormenta", "⛈️")
        case 96, 99: return ("Tormenta con granizo", "⛈️")
        default: return ("—", "🌡️")
        }
    }
}
