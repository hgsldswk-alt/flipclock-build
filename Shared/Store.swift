import Foundation

struct AppData: Codable, Equatable {
    static let freePresetLimit = 5
    var version = 1
    var face = FaceConfiguration()
    var settings = ClockSettings()
    var entitlement = Entitlement()
    var timer: FocusTimer?
    var stopwatch = Stopwatch()
    var stats = FocusStats()
    var presetSeconds: [Int] = []
    var usedPremiumPreviews: Set<String> = []
    var widgetPreviewEnds: [String: Date] = [:]
    var firstLaunchPaywallHandled = false
    var hintShown = false
    var expiryNoticeShown = false
    var lowBatteryNoticeShown = false
    var reviewedVersions: [String] = []
    init() {}
    enum CodingKeys: String, CodingKey {
        case version, face, settings, entitlement, timer, stopwatch, stats, presetSeconds, usedPremiumPreviews, widgetPreviewEnds, firstLaunchPaywallHandled, hintShown, expiryNoticeShown, lowBatteryNoticeShown, reviewedVersions
    }
    private enum LegacyCodingKeys: String, CodingKey { case recentMinutes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        face = try c.decodeIfPresent(FaceConfiguration.self, forKey: .face) ?? FaceConfiguration()
        settings = try c.decodeIfPresent(ClockSettings.self, forKey: .settings) ?? ClockSettings()
        entitlement = try c.decodeIfPresent(Entitlement.self, forKey: .entitlement)
            ?? Entitlement(trialDays: Entitlement.legacyTrialDays)
        timer = try c.decodeIfPresent(FocusTimer.self, forKey: .timer)
        stopwatch = try c.decodeIfPresent(Stopwatch.self, forKey: .stopwatch) ?? Stopwatch()
        stats = try c.decodeIfPresent(FocusStats.self, forKey: .stats) ?? FocusStats()
        if let seconds = try c.decodeIfPresent([Int].self, forKey: .presetSeconds) {
            presetSeconds = seconds.filter(CountdownDuration.range.contains)
        } else {
            let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
            let minutes = try legacy.decodeIfPresent([Int].self, forKey: .recentMinutes) ?? []
            presetSeconds = minutes.filter { (1...180).contains($0) }.map { $0 * 60 }
        }
        usedPremiumPreviews = try c.decodeIfPresent(Set<String>.self, forKey: .usedPremiumPreviews) ?? []
        widgetPreviewEnds = try c.decodeIfPresent([String: Date].self, forKey: .widgetPreviewEnds) ?? [:]
        firstLaunchPaywallHandled = try c.decodeIfPresent(Bool.self, forKey: .firstLaunchPaywallHandled) ?? true
        hintShown = try c.decodeIfPresent(Bool.self, forKey: .hintShown) ?? false
        expiryNoticeShown = try c.decodeIfPresent(Bool.self, forKey: .expiryNoticeShown) ?? false
        lowBatteryNoticeShown = try c.decodeIfPresent(Bool.self, forKey: .lowBatteryNoticeShown) ?? false
        reviewedVersions = try c.decodeIfPresent([String].self, forKey: .reviewedVersions) ?? []
    }

    func canAddPreset(premium: Bool) -> Bool { premium || presetSeconds.count < Self.freePresetLimit }

    func canPreview(_ feature: PremiumFeature) -> Bool { !usedPremiumPreviews.contains(feature.rawValue) }

    mutating func markPreviewUsed(_ feature: PremiumFeature) { usedPremiumPreviews.insert(feature.rawValue) }
}
enum Store {
    static let key = "FlipClock.state.v1"
    static var defaults: UserDefaults {
        let group = Bundle.main.object(forInfoDictionaryKey: "FlipClockAppGroup") as? String ?? "group.com.hgsldswk.flipclock"
        return UserDefaults(suiteName: group) ?? .standard
    }
    static func load(from defaults: UserDefaults = Store.defaults) throws -> AppData {
        guard let data = defaults.data(forKey: key) else { return AppData() }
        let result = try JSONDecoder().decode(AppData.self, from: data)
        guard result.version <= 1 else { throw CocoaError(.coderReadCorrupt) }
        return result
    }
    static func save(_ data: AppData, to defaults: UserDefaults = Store.defaults) throws { defaults.set(try JSONEncoder().encode(data), forKey: key) }
}
