import XCTest

final class StatsStoreAndEntitlementTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; c.firstWeekday = 2; c.minimumDaysInFirstWeek = 4; return c
    }
    private func date(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    func testCrossMonthMidnightAndWeekStatistics() {
        var stats = FocusStats()
        stats.records = [FocusRecord(id: UUID(), startedAt: date(10, 31, 23, 50), duration: 1200, completed: true),
                         FocusRecord(id: UUID(), startedAt: date(11, 1), duration: 1800, completed: true)]
        XCTAssertEqual(stats.todayMinutes(now: date(10, 31), calendar: calendar), 10)
        XCTAssertEqual(stats.todayMinutes(now: date(11, 1), calendar: calendar), 40)
        XCTAssertEqual(stats.weekMinutes(now: date(11, 1), calendar: calendar), 50)
        XCTAssertEqual(stats.totalMinutes, 50); XCTAssertEqual(stats.streak(now: date(11, 1), calendar: calendar), 2)
        XCTAssertEqual(stats.streak(now: date(11, 2), calendar: calendar), 2)
        XCTAssertEqual(stats.streak(now: date(11, 3), calendar: calendar), 0)
    }
    func testPausedFragmentsAccumulateForStreakAndDST() {
        var stats = FocusStats()
        stats.records = [0, 120].map { FocusRecord(id: UUID(), startedAt: date(11, 1).addingTimeInterval(Double($0)), duration: 40, completed: false) }
        XCTAssertEqual(stats.streak(now: date(11, 1), calendar: calendar), 1)
        var dst = calendar; dst.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let start = dst.date(from: DateComponents(year: 2026, month: 3, day: 8))!
        stats.records = [FocusRecord(id: UUID(), startedAt: start, duration: 23 * 3600, completed: true)]
        XCTAssertEqual(stats.todayMinutes(now: start.addingTimeInterval(3600), calendar: dst), 23 * 60)
    }
    func testFreeHistoryUsesSevenCalendarDaysWithoutDeletingOlderRecords() {
        let now = date(11, 14)
        let older = FocusRecord(id: UUID(), startedAt: date(11, 7), duration: 60, completed: true)
        let crossing = FocusRecord(id: UUID(), startedAt: date(11, 7, 23, 55), duration: 600, completed: false)
        let boundary = FocusRecord(id: UUID(), startedAt: date(11, 8, 0), duration: 60, completed: true)
        let today = FocusRecord(id: UUID(), startedAt: now, duration: 1500, completed: true)
        var stats = FocusStats()
        stats.records = [today, older, crossing, boundary]
        XCTAssertEqual(stats.history(now: now, full: false, calendar: calendar), [today, boundary])
        XCTAssertEqual(stats.history(now: now, full: true, calendar: calendar), [today, boundary, crossing, older])
        let csv = stats.exportCSV()
        XCTAssertTrue(csv.hasPrefix("started_at_utc,duration_seconds,completed\r\n"))
        XCTAssertTrue(csv.contains("2026-11-07T12:00:00Z,60.0,true"))
    }
    func testPreviewUsagePersistsIndependentlyAndOldPresetsRemainAboveLimit() throws {
        let legacy = Data(#"{"recentMinutes":[2,4,6,7,8,9,11,13]}"#.utf8)
        var data = try JSONDecoder().decode(AppData.self, from: legacy)
        XCTAssertEqual(data.presetSeconds, [120, 240, 360, 420, 480, 540, 660, 780])
        XCTAssertFalse(data.canAddPreset(premium: false))
        XCTAssertTrue(data.canAddPreset(premium: true))
        XCTAssertTrue(data.canPreview(.theme))
        data.markPreviewUsed(.theme)
        data.markPreviewUsed(.theme)
        let restored = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(restored.usedPremiumPreviews, [PremiumFeature.theme.rawValue])
        XCTAssertFalse(restored.canPreview(.theme))
        XCTAssertTrue(restored.canPreview(.font))
        XCTAssertTrue(restored.canPreview(.export))
        XCTAssertEqual(restored.presetSeconds, data.presetSeconds)
        data.presetSeconds = [30, 90, 300, 3600, 10800]
        XCTAssertFalse(data.canAddPreset(premium: false))
        data.presetSeconds.removeLast()
        XCTAssertTrue(data.canAddPreset(premium: false))
    }
    func testDeskClockToolsPreserveOlderSettingsAndRoundTrip() throws {
        var settings = try JSONDecoder().decode(ClockSettings.self, from: Data(#"{"keepAwake":false,"dim":0.5}"#.utf8))
        XCTAssertFalse(settings.keepAwake)
        XCTAssertEqual(settings.dim, 0.5)
        XCTAssertEqual(settings.clockQuote, "")
        XCTAssertNil(settings.dailyAlarm)
        settings.clockQuote = "10:24"
        settings.dailyAlarm = DailyAlarm(hour: 7, minute: 30, sound: "soft")
        XCTAssertEqual(try JSONDecoder().decode(ClockSettings.self, from: JSONEncoder().encode(settings)), settings)
    }

    func testMilestonesAreClaimedOnceAndSurviveReload() throws {
        let now = date(11, 18); var stats = FocusStats()
        for day in 0..<30 {
            stats.records.append(FocusRecord(id: UUID(), startedAt: calendar.date(byAdding: .day, value: -day, to: now)!, duration: 17 * 3600, completed: true))
        }
        XCTAssertEqual(Set(stats.claimMilestones(now: now, calendar: calendar)), Set(["hours-10", "hours-50", "hours-100", "hours-500", "days-7", "days-30"]))
        var restored = try JSONDecoder().decode(FocusStats.self, from: JSONEncoder().encode(stats))
        XCTAssertTrue(restored.claimMilestones(now: now, calendar: calendar).isEmpty)
    }
    func testOldDataDefaultsAndRoundTrip() throws {
        let old = Data(#"{"face":{"faceID":"paper"},"settings":{"plan":{"focus":30}},"stats":{},"stopwatch":{}}"#.utf8)
        let state = try JSONDecoder().decode(AppData.self, from: old)
        XCTAssertEqual(state.face.faceID, "paper"); XCTAssertTrue(state.face.showDate)
        XCTAssertEqual(state.settings.plan.focus, 30); XCTAssertEqual(state.settings.plan.shortBreak, 5)
        XCTAssertEqual(state.settings.nightWindow.end, 7); XCTAssertTrue(state.stats.records.isEmpty)
        XCTAssertEqual(state.entitlement.trialDays, 30)
        let name = "FlipClockTests.\(UUID().uuidString)"; let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(try Store.load(from: defaults).face.faceID, "ink")
        try Store.save(state, to: defaults); XCTAssertEqual(try Store.load(from: defaults), state)
        defaults.set(Data("corrupt".utf8), forKey: Store.key)
        XCTAssertThrowsError(try Store.load(from: defaults)); XCTAssertEqual(defaults.data(forKey: Store.key), Data("corrupt".utf8))
        defaults.set(Data(#"{"version":99}"#.utf8), forKey: Store.key); XCTAssertThrowsError(try Store.load(from: defaults))
    }
    func testFreshInstallIsFreeUntilPurchasedAndPersistsZeroDays() throws {
        let name = "FlipClockTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        var state = try Store.load(from: defaults)
        let start = state.entitlement.firstOpen
        XCTAssertEqual(state.entitlement.trialDays, 0)
        XCTAssertEqual(state.entitlement.trialEnd, start)
        XCTAssertEqual(state.entitlement.remainingDays(at: start), 0)
        XCTAssertFalse(state.entitlement.hasPro(at: start.addingTimeInterval(-1), freePeriod: false))
        XCTAssertFalse(state.entitlement.hasPro(at: start, freePeriod: false))
        XCTAssertTrue(state.entitlement.hasPro(at: start, freePeriod: true))
        try Store.save(state, to: defaults)
        let reloaded = try Store.load(from: defaults).entitlement
        XCTAssertEqual(reloaded.trialDays, 0)
        XCTAssertFalse(reloaded.hasPro(at: start.addingTimeInterval(1000 * 86400), freePeriod: false))
        state.entitlement.purchasedPro = true
        XCTAssertTrue(state.entitlement.hasPro(at: start.addingTimeInterval(1000 * 86400), freePeriod: false))
    }
    func testLegacyFiveMinutePresetAndSecondPresetsRoundTrip() throws {
        let legacy = Data(#"{"recentMinutes":[5],"firstLaunchPaywallHandled":false,"entitlement":{"trialDays":0}}"#.utf8)
        var data = try JSONDecoder().decode(AppData.self, from: legacy)
        XCTAssertEqual(data.presetSeconds, [300])
        XCTAssertEqual(data.entitlement.trialDays, 0)
        XCTAssertFalse(data.firstLaunchPaywallHandled)
        XCTAssertFalse(AppData().firstLaunchPaywallHandled)
        XCTAssertTrue(try JSONDecoder().decode(AppData.self, from: Data("{}".utf8)).firstLaunchPaywallHandled)
        data.presetSeconds += [30, 90, 10800]
        data.firstLaunchPaywallHandled = true
        let encoded = try JSONEncoder().encode(data)
        let restored = try JSONDecoder().decode(AppData.self, from: encoded)
        XCTAssertEqual(restored.presetSeconds, [300, 30, 90, 10800])
        XCTAssertTrue(restored.firstLaunchPaywallHandled)

        let both = Data(#"{"recentMinutes":[5],"presetSeconds":[]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(AppData.self, from: both).presetSeconds, [])
    }
    func testLegacyDataWithoutTrialDaysKeepsOriginalThirtyDays() throws {
        let start = date(11, 1)
        let firstOpen = start.addingTimeInterval(-100 * 86400).timeIntervalSinceReferenceDate
        let legacy = Data(#"{"entitlement":{"firstOpen":\#(firstOpen),"proStartedAt":\#(start.timeIntervalSinceReferenceDate)}}"#.utf8)
        let value = try JSONDecoder().decode(AppData.self, from: legacy).entitlement
        XCTAssertEqual(value.trialDays, 30)
        XCTAssertEqual(value.trialStart, start)
        XCTAssertEqual(value.trialEnd, start.addingTimeInterval(30 * 86400))
        XCTAssertTrue(value.hasPro(at: start.addingTimeInterval(1000 * 86400), freePeriod: true))
        XCTAssertTrue(value.hasPro(at: start, freePeriod: false))
        XCTAssertTrue(value.hasPro(at: start.addingTimeInterval(30 * 86400 - 0.001), freePeriod: false))
        XCTAssertFalse(value.hasPro(at: start.addingTimeInterval(30 * 86400), freePeriod: false))
        XCTAssertEqual(value.remainingDays(at: start), 30)
        XCTAssertEqual(value.remainingDays(at: value.trialEnd), 0)
        let saved = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(Entitlement.self, from: saved), value)
    }
    func testRestoreLegacyReceiptUsesOriginalDateAndNeverExtendsAccess() {
        let now = date(11, 15)
        let receiptDate = now.addingTimeInterval(-10 * 86400)
        var fresh = Entitlement(firstOpen: now)
        fresh.restoreLegacyTrial(originalPurchaseDate: receiptDate)
        fresh.restoreLegacyTrial(originalPurchaseDate: now)
        XCTAssertEqual(fresh.trialStart, receiptDate)
        XCTAssertEqual(fresh.remainingDays(at: now), 20)
        XCTAssertTrue(fresh.hasPro(at: now, freePeriod: false))
        XCTAssertFalse(fresh.hasPro(at: receiptDate.addingTimeInterval(30 * 86400), freePeriod: false))
        XCTAssertFalse(fresh.purchasedPro)

        let previousStart = receiptDate.addingTimeInterval(-25 * 86400)
        var expired = Entitlement(firstOpen: previousStart, proStartedAt: previousStart, trialDays: 30)
        expired.restoreLegacyTrial(originalPurchaseDate: receiptDate)
        XCTAssertEqual(expired.trialStart, previousStart)
        XCTAssertFalse(expired.hasPro(at: now, freePeriod: false))
    }
}
