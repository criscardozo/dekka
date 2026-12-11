import Foundation
import DekkaCore

final class WeatherProvider {
    private(set) var latest: WeatherInfo?
    private(set) var lastError: String?
    private var resolved: (config: WeatherConfig, name: String, lat: Double, lon: Double)?

    func refresh(config: WeatherConfig?, completion: @escaping () -> Void) {
        guard let config, config.place?.isEmpty == false || (config.latitude != nil && config.longitude != nil) else {
            latest = nil
            lastError = "Configurá \"weather\" en config.json"
            completion()
            return
        }
        locate(config) { [weak self] location in
            guard let self else { return }
            guard let location else {
                self.lastError = "No encontré la ubicación \"\(config.place ?? "")\""
                completion()
                return
            }
            let url = OpenMeteo.forecastURL(latitude: location.lat, longitude: location.lon)
            URLSession.shared.dataTask(with: url) { data, _, error in
                DispatchQueue.main.async {
                    if let data, let info = try? OpenMeteo.parseForecast(data, place: location.name, now: Time.ms(Date())) {
                        self.latest = info
                        self.lastError = nil
                    } else {
                        self.lastError = error?.localizedDescription ?? "Respuesta inválida de Open-Meteo"
                    }
                    completion()
                }
            }.resume()
        }
    }

    private func locate(_ config: WeatherConfig, completion: @escaping ((name: String, lat: Double, lon: Double)?) -> Void) {
        if let lat = config.latitude, let lon = config.longitude {
            completion((config.place ?? "", lat, lon))
            return
        }
        if let resolved, resolved.config == config {
            completion((resolved.name, resolved.lat, resolved.lon))
            return
        }
        guard let place = config.place else { completion(nil); return }
        URLSession.shared.dataTask(with: OpenMeteo.geocodingURL(place: place)) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let data, let hit = try? OpenMeteo.parseGeocoding(data) else { completion(nil); return }
                self?.resolved = (config, hit.name, hit.latitude, hit.longitude)
                completion((hit.name, hit.latitude, hit.longitude))
            }
        }.resume()
    }
}
