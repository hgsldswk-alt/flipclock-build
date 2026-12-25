import CoreLocation
import Network
import SwiftUI
import UIKit
import WeatherKit

@MainActor
final class ClockWeather: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    private let cache: ClockWeatherCache
    private lazy var locationManager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
        return manager
    }()
    @Published private var authorized = false
    @Published private var snapshot: ClockWeatherSnapshot?
    @Published private var usingCache = true
    @Published private var offline = false
    @Published private var refreshFailed = false
    private var networkMonitor: NWPathMonitor?
    private var askedForAuthorization = false
    private var locating = false
    private var lastLocationAttempt: Date?
    private var fetch: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        cache = ClockWeatherCache(defaults: defaults)
        super.init()
        snapshot = cache.snapshot
        removeExpiredCache(at: Date())
    }

    func visible(at now: Date) -> ClockWeatherSnapshot? {
        guard offline || !refreshFailed else { return nil }
        return ClockWeatherCache.visible(snapshot, authorized: authorized, at: now)
    }

    func isShowingCache(_ snapshot: ClockWeatherSnapshot, at now: Date) -> Bool {
        offline || usingCache || ClockWeatherCache.isExpired(snapshot, at: now)
    }

    func refresh(allowAuthorization: Bool = false) {
        let now = Date()
        removeExpiredCache(at: now)
        if locationManager.authorizationStatus == .notDetermined {
            if allowAuthorization && !askedForAuthorization {
                askedForAuthorization = true
                locationManager.requestWhenInUseAuthorization()
            }
            return
        }
        guard authorized else { return }
        startNetworkMonitor()
        guard !offline, !locating, fetch == nil, cache.mayRequest(at: now) else { return }
        if let lastLocationAttempt, now.timeIntervalSince(lastLocationAttempt) < ClockWeatherCache.refreshInterval { return }
        lastLocationAttempt = now
        locating = true
        locationManager.requestLocation()
    }

    func stop() {
        if locating { locationManager.stopUpdatingLocation() }
        locating = false
        lastLocationAttempt = nil
        fetch?.cancel()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let allowed = status == .authorizedWhenInUse || status == .authorizedAlways
        if authorized != allowed { authorized = allowed }
        if !allowed {
            stop()
            cache.clear()
            snapshot = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard locating else { return }
        locating = false
        refreshFailed = true
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard locating else { return }
        locating = false
        guard authorized, !offline, UIApplication.shared.applicationState == .active else {
            lastLocationAttempt = nil
            return
        }
        guard let location = locations.last, location.horizontalAccuracy >= 0 else {
            refreshFailed = true
            return
        }
        let now = Date()
        guard cache.mayRequest(at: now) else { return }
        cache.recordAttempt(at: now)

        fetch = Task { [weak self] in
            guard let self else { return }
            defer { self.fetch = nil }
            do {
                let weather = try await WeatherService.shared.weather(for: location)
                let current = weather.currentWeather
                let attribution = try await WeatherService.shared.attribution
                let mark: Data
                if let cached = self.snapshot, cached.legalURL == attribution.legalPageURL {
                    mark = cached.mark
                } else {
                    let request = URLRequest(url: attribution.combinedMarkLightURL, timeoutInterval: 10)
                    let (data, _) = try await URLSession.shared.data(for: request)
                    guard UIImage(data: data) != nil else { self.refreshFailed = true; return }
                    mark = data
                }
                guard !Task.isCancelled, self.authorized else { return }
                let fetchedAt = Date()
                let days = weather.dailyForecast.forecast
                let day = days.last(where: { $0.date <= fetchedAt }).map { forecast in
                    let end = days.first(where: { $0.date > forecast.date })?.date
                        ?? forecast.date.addingTimeInterval(24 * 60 * 60)
                    return ClockWeatherSnapshot.Day(
                        start: forecast.date, end: end,
                        highCelsius: forecast.highTemperature.converted(to: .celsius).value,
                        lowCelsius: forecast.lowTemperature.converted(to: .celsius).value,
                        precipitationChance: forecast.precipitationChance,
                        sunrise: forecast.sun.sunrise, sunset: forecast.sun.sunset
                    )
                }
                let update = ClockWeatherSnapshot(
                    fetchedAt: fetchedAt, observedAt: current.date, expiresAt: current.metadata.expirationDate,
                    celsius: current.temperature.converted(to: .celsius).value, symbol: current.symbolName,
                    day: day, legalURL: attribution.legalPageURL, mark: mark
                )
                self.cache.save(update)
                self.snapshot = update
                self.usingCache = false
                self.refreshFailed = false
            } catch {
                if !Task.isCancelled { self.refreshFailed = true }
            }
        }
    }

    private func startNetworkMonitor() {
        guard networkMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status == .unsatisfied
            Task { @MainActor [weak self] in
                if let self, self.offline != offline { self.offline = offline }
            }
        }
        monitor.start(queue: .main)
        networkMonitor = monitor
    }

    private func removeExpiredCache(at now: Date) {
        if let snapshot, ClockWeatherCache.visible(snapshot, authorized: true, at: now) == nil {
            cache.clear()
            self.snapshot = nil
        }
    }
}
