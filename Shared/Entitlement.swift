import Foundation

enum PremiumFeature: String, CaseIterable, Identifiable {
    case theme, font, colors, flipSound, alertSound, chime, scheduledNight
    case focusPlan, autoAdvance, timerAdjustment, lap, liveActivity, earlyAlert
    case fullHistory, focusStatistics, export, shareCode, cleanShare
    case largerWidgets, lockScreenWidget, standbyWidget, transparentWidget

    var id: String { rawValue }
    var isWidget: Bool {
        switch self {
        case .largerWidgets, .lockScreenWidget, .standbyWidget, .transparentWidget: return true
        default: return false
        }
    }
}

struct Entitlement: Codable, Equatable {
    var firstOpen = Date()
    var proStartedAt: Date?
    var trialClaimedAt: Date?
    var purchasedPro = false
    var trialDays: Int
    static let legacyTrialDays = 30

    init(firstOpen: Date = Date(), proStartedAt: Date? = nil, trialClaimedAt: Date? = nil, purchasedPro: Bool = false, trialDays: Int = 0) {
        self.firstOpen = firstOpen; self.proStartedAt = proStartedAt
        self.trialClaimedAt = trialClaimedAt; self.purchasedPro = purchasedPro
        self.trialDays = trialDays
    }
    enum CodingKeys: String, CodingKey { case firstOpen, proStartedAt, trialClaimedAt, purchasedPro, trialDays }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstOpen = try c.decodeIfPresent(Date.self, forKey: .firstOpen) ?? Date()
        proStartedAt = try c.decodeIfPresent(Date.self, forKey: .proStartedAt)
        trialClaimedAt = try c.decodeIfPresent(Date.self, forKey: .trialClaimedAt)
        purchasedPro = try c.decodeIfPresent(Bool.self, forKey: .purchasedPro) ?? false
        trialDays = try c.decodeIfPresent(Int.self, forKey: .trialDays) ?? Self.legacyTrialDays
    }

    mutating func restoreLegacyTrial(originalPurchaseDate: Date) {
        trialClaimedAt = min(trialClaimedAt ?? originalPurchaseDate, originalPurchaseDate)
        trialDays = Self.legacyTrialDays
    }

    var trialStart: Date { trialClaimedAt.map { min($0, proStartedAt ?? $0) } ?? proStartedAt ?? firstOpen }
    var trialEnd: Date { trialStart.addingTimeInterval(Double(trialDays) * 86400) }
    func hasPro(at now: Date, freePeriod: Bool = Launch.isFree) -> Bool {
        if freePeriod || purchasedPro { return true }
        guard trialDays > 0 else { return false }
        return (proStartedAt == nil && trialClaimedAt == nil) || (now >= trialStart && now < trialEnd)
    }
    func remainingDays(at now: Date) -> Int {
        guard trialDays > 0 else { return 0 }
        return max(0, min(trialDays, Int(ceil(trialEnd.timeIntervalSince(now) / 86400))))
    }
}
