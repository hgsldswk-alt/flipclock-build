import Foundation

struct ClockSettings: Codable, Equatable {
    var keepAwake: Bool = true
    var burnIn: Bool = true
    var flipSound: String = "off"
    var flipVolume: Double = 0.25
    var alertSound: String = "bell"
    var alertVolume: Double = 0.5
    var vibrateOnly: Bool = false
    var respectSilent: Bool = false
    var earlyTimerAlert = false
    var chime: String = "off"
    var chimeWindow: HourWindow = HourWindow()
    var nightMode: String = "off"
    var nightWindow: HourWindow = HourWindow(start: 22, end: 7)
    var plan: FocusPlan = FocusPlan()
    var transparentWidget: Bool = false
    var orientation: String = "system"
    var clockQuote = ""
    var countdownTitle = ""
    var countdownDate: Date?
    var dailyAlarm: DailyAlarm?
    var dim: Double = 0
    init() {}
    enum CodingKeys: String, CodingKey { case keepAwake, burnIn, flipSound, flipVolume, alertSound, alertVolume, vibrateOnly, respectSilent, earlyTimerAlert, chime, chimeWindow, nightMode, nightWindow, plan, transparentWidget, orientation, dim, clockQuote, dailyAlarm, countdownTitle, countdownDate }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? true
        burnIn = try c.decodeIfPresent(Bool.self, forKey: .burnIn) ?? true
        flipSound = try c.decodeIfPresent(String.self, forKey: .flipSound) ?? "off"
        flipVolume = try c.decodeIfPresent(Double.self, forKey: .flipVolume) ?? 0.25
        alertSound = try c.decodeIfPresent(String.self, forKey: .alertSound) ?? "bell"
        alertVolume = try c.decodeIfPresent(Double.self, forKey: .alertVolume) ?? 0.5
        vibrateOnly = try c.decodeIfPresent(Bool.self, forKey: .vibrateOnly) ?? false
        respectSilent = try c.decodeIfPresent(Bool.self, forKey: .respectSilent) ?? false
        earlyTimerAlert = try c.decodeIfPresent(Bool.self, forKey: .earlyTimerAlert) ?? false
        chime = try c.decodeIfPresent(String.self, forKey: .chime) ?? "off"
        chimeWindow = try c.decodeIfPresent(HourWindow.self, forKey: .chimeWindow) ?? HourWindow()
        nightMode = try c.decodeIfPresent(String.self, forKey: .nightMode) ?? "off"
        nightWindow = try c.decodeIfPresent(HourWindow.self, forKey: .nightWindow) ?? HourWindow(start: 22, end: 7)
        plan = try c.decodeIfPresent(FocusPlan.self, forKey: .plan) ?? FocusPlan()
        transparentWidget = try c.decodeIfPresent(Bool.self, forKey: .transparentWidget) ?? false
        orientation = try c.decodeIfPresent(String.self, forKey: .orientation) ?? "system"
        clockQuote = try c.decodeIfPresent(String.self, forKey: .clockQuote) ?? ""
        dailyAlarm = try c.decodeIfPresent(DailyAlarm.self, forKey: .dailyAlarm)
        countdownTitle = try c.decodeIfPresent(String.self, forKey: .countdownTitle) ?? ""
        countdownDate = try c.decodeIfPresent(Date.self, forKey: .countdownDate)
        dim = min(0.8, max(0, try c.decodeIfPresent(Double.self, forKey: .dim) ?? 0))
    }
    func isNight(at date: Date, calendar: Calendar = .current) -> Bool {
        nightMode == "manual" || (nightMode == "auto" && nightWindow.contains(calendar.component(.hour, from: date), endInclusive: false))
    }
}

struct DailyAlarm: Codable, Equatable {
    var hour = 7
    var minute = 0
    var sound = "bell"
}
