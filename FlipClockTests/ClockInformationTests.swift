import Foundation
import XCTest

final class ClockInformationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testRowSettingsRoundTripInUserDefaults() throws {
        try withDefaults { defaults in
            var settings = ClockInformationSettings.load(from: defaults)
            XCTAssertEqual(settings.order, [.date, .battery, .weather, .sun])
            XCTAssertFalse(settings.carousel)
            settings.order = [.sun, .weather, .date, .battery]
            settings.weather = true
            settings.battery = true
            settings.carousel = true
            settings.save(to: defaults)

            let restored = ClockInformationSettings.load(from: defaults)
            XCTAssertEqual(restored.order, [.sun, .weather, .date, .battery])
            XCTAssertEqual(restored, settings)
        }
    }

    func testCarouselUsesInjectedClockForFiveMinuteIntervalAndSixSecondWindow() {
        var now = start
        var carousel = WeatherCarousel { now }
        carousel.update(enabled: true)
        XCTAssertFalse(carousel.showsTemperature())

        now = start.addingTimeInterval(299.999)
        carousel.update(enabled: true)
        XCTAssertFalse(carousel.showsTemperature())
        now = start.addingTimeInterval(300)
        XCTAssertTrue(carousel.showsTemperature())
        now = start.addingTimeInterval(305.999)
        XCTAssertTrue(carousel.showsTemperature())
        now = start.addingTimeInterval(306)
        XCTAssertFalse(carousel.showsTemperature())
        now = start.addingTimeInterval(600)
        XCTAssertTrue(carousel.showsTemperature())

        carousel.update(enabled: false)
        XCTAssertFalse(carousel.showsTemperature())
        carousel.update(enabled: true)
        XCTAssertFalse(carousel.showsTemperature())
    }

    func testWeatherCacheExpiryAndOfflineRetention() throws {
        try withDefaults { defaults in
            let cache = ClockWeatherCache(defaults: defaults)
            cache.save(self.sample())
            let snapshot = try XCTUnwrap(cache.snapshot)
            XCTAssertFalse(ClockWeatherCache.isExpired(snapshot, at: self.start.addingTimeInterval(1799)))
            XCTAssertTrue(ClockWeatherCache.isExpired(snapshot, at: self.start.addingTimeInterval(1800)))
            XCTAssertTrue(ClockWeatherCache.isExpired(self.sample(expiresAfter: 900), at: self.start.addingTimeInterval(900)))
            XCTAssertNotNil(ClockWeatherCache.visible(snapshot, authorized: true, at: self.start.addingTimeInterval(1800)))
            XCTAssertNil(ClockWeatherCache.visible(snapshot, authorized: true, at: self.start.addingTimeInterval(86_400)))
        }
    }

    func testWeatherRowIsHiddenWithoutAuthorizationEvenWithCache() {
        let snapshot = sample()
        XCTAssertNotNil(ClockWeatherCache.visible(snapshot, authorized: true, at: start))
        XCTAssertNil(ClockWeatherCache.visible(snapshot, authorized: false, at: start))
        XCTAssertNil(ClockWeatherCache.visible(nil, authorized: true, at: start))
    }

    func testCachedDailyForecastIsHiddenAtTheNextDayBoundary() {
        let end = start.addingTimeInterval(86_400)
        let day = ClockWeatherSnapshot.Day(start: start, end: end, highCelsius: 18, lowCelsius: 12,
                                           precipitationChance: 0.25, sunrise: nil, sunset: nil)
        let snapshot = sample(day: day)
        XCTAssertNotNil(snapshot.today(at: start))
        XCTAssertNotNil(snapshot.today(at: end.addingTimeInterval(-1)))
        XCTAssertNil(snapshot.today(at: end))
    }

    func testWeatherRequestThrottleSurvivesCacheRecreationAndFailedRequests() throws {
        try withDefaults { defaults in
            let cache = ClockWeatherCache(defaults: defaults)
            XCTAssertTrue(cache.mayRequest(at: self.start))
            cache.recordAttempt(at: self.start)

            let reopened = ClockWeatherCache(defaults: defaults)
            XCTAssertNil(reopened.snapshot)
            XCTAssertFalse(reopened.mayRequest(at: self.start.addingTimeInterval(-1)))
            XCTAssertFalse(reopened.mayRequest(at: self.start.addingTimeInterval(1799)))
            XCTAssertTrue(reopened.mayRequest(at: self.start.addingTimeInterval(1800)))
        }
    }

    private func sample(expiresAfter: TimeInterval = 3600, day: ClockWeatherSnapshot.Day? = nil) -> ClockWeatherSnapshot {
        ClockWeatherSnapshot(fetchedAt: start, observedAt: start, expiresAt: start.addingTimeInterval(expiresAfter),
                             celsius: 16, symbol: "sun.max", day: day,
                             legalURL: URL(string: "https://example.invalid/weather")!, mark: Data())
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "ClockInformationTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }
}
