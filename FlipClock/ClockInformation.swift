import Foundation

enum ClockInformationRow: String, CaseIterable, Identifiable {
    case date, battery, weather, sun

    var id: Self { self }

    var title: String {
        switch self {
        case .date: return L.t("日期")
        case .battery: return L.t("电量")
        case .weather: return L.t("天气")
        case .sun: return L.t("日出日落")
        }
    }
}

struct ClockInformationSettings: Codable, Equatable {
    private static let key = "FlipClock.clockInformation"
    private var rowIDs = ClockInformationRow.allCases.map(\.rawValue)
    var battery = false
    var weather = false
    var sun = false
    var carousel = false

    var needsWeather: Bool { weather || sun || carousel }

    var order: [ClockInformationRow] {
        get {
            var seen = Set<ClockInformationRow>()
            return (rowIDs.compactMap(ClockInformationRow.init(rawValue:)) + ClockInformationRow.allCases)
                .filter { seen.insert($0).inserted }
        }
        set { rowIDs = newValue.map(\.rawValue) }
    }

    static func load(from defaults: UserDefaults) -> Self {
        guard let data = defaults.data(forKey: key) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }
}

struct WeatherCarousel {
    private let now: () -> Date
    private var start: Date?

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    mutating func update(enabled: Bool, at date: Date? = nil) {
        guard enabled else { start = nil; return }
        let date = date ?? now()
        if start.map({ $0 > date }) ?? true { start = date }
    }

    func showsTemperature(at date: Date? = nil) -> Bool {
        guard let start else { return false }
        let elapsed = (date ?? now()).timeIntervalSince(start)
        return elapsed >= 300 && elapsed.truncatingRemainder(dividingBy: 300) < 6
    }
}

struct ClockWeatherSnapshot: Codable {
    struct Day: Codable {
        let start: Date
        let end: Date
        let highCelsius: Double
        let lowCelsius: Double
        let precipitationChance: Double
        let sunrise: Date?
        let sunset: Date?
    }

    let fetchedAt: Date
    let observedAt: Date
    let expiresAt: Date
    let celsius: Double
    let symbol: String
    let day: Day?
    let legalURL: URL
    let mark: Data

    func today(at now: Date) -> Day? {
        guard let day, day.start <= now, now < day.end else { return nil }
        return day
    }
}

struct ClockWeatherCache {
    static let refreshInterval: TimeInterval = 30 * 60
    static let retention: TimeInterval = 24 * 60 * 60
    private static let snapshotKey = "FlipClock.weatherSnapshot"
    private static let attemptKey = "FlipClock.weatherLastAttempt"
    let defaults: UserDefaults

    var snapshot: ClockWeatherSnapshot? {
        guard let data = defaults.data(forKey: Self.snapshotKey) else { return nil }
        return try? JSONDecoder().decode(ClockWeatherSnapshot.self, from: data)
    }

    func recordAttempt(at now: Date) {
        defaults.set(now, forKey: Self.attemptKey)
    }

    func mayRequest(at now: Date) -> Bool {
        guard let lastAttempt = defaults.object(forKey: Self.attemptKey) as? Date else { return true }
        return now.timeIntervalSince(lastAttempt) >= Self.refreshInterval
    }

    func save(_ snapshot: ClockWeatherSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: Self.snapshotKey)
        }
    }

    func clear() { defaults.removeObject(forKey: Self.snapshotKey) }

    static func isExpired(_ snapshot: ClockWeatherSnapshot, at now: Date) -> Bool {
        now >= snapshot.expiresAt || now.timeIntervalSince(snapshot.fetchedAt) >= refreshInterval
    }

    static func visible(_ snapshot: ClockWeatherSnapshot?, authorized: Bool, at now: Date) -> ClockWeatherSnapshot? {
        guard authorized, let snapshot else { return nil }
        let age = now.timeIntervalSince(snapshot.fetchedAt)
        guard age >= 0, age < retention else { return nil }
        return snapshot
    }
}
