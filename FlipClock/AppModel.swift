import SwiftUI
import StoreKit
import WidgetKit
import UIKit
import UserNotifications
import ActivityKit

enum SheetRoute: String, Identifiable { case picker, share, settings, paywall, help, statistics, focusHistory, focusCharts, clockTools
    var id: String { rawValue }
}
enum ClockScreen: Equatable { case clock, focus, timers, stopwatch }
enum PurchaseFeedback: String {
    case pending, unverified, purchaseFailed, restored, nothingToRestore, restoreFailed

    var text: String {
        switch self {
        case .pending: return L.t("购买正在等待批准。")
        case .unverified: return L.t("无法验证购买，请尝试恢复购买。")
        case .purchaseFailed: return L.t("购买未完成，请稍后重试。")
        case .restored: return L.t("已恢复购买权益。")
        case .nothingToRestore: return L.t("未找到可恢复的购买权益。")
        case .restoreFailed: return L.t("恢复购买失败，请稍后重试。")
        }
    }

    var symbol: String {
        switch self {
        case .pending: return "clock"
        case .restored: return "checkmark.circle"
        case .nothingToRestore: return "info.circle"
        default: return "exclamationmark.circle"
        }
    }
}

struct PremiumPreviewRequest {
    let feature: PremiumFeature
    let perform: (Bool) -> Bool
}

@MainActor
final class AppModel: ObservableObject {
    @Published var data: AppData
    @Published private(set) var clockInformation = ClockInformationSettings()
    @Published var now = Date()
    @Published var screen: ClockScreen = .clock
    @Published var sheet: SheetRoute?
    @Published var message: String?
    @Published var milestones: [String] = []
    @Published var completionVisible = false
    @Published var proProduct: Product?
    @Published var purchasing = false
    @Published var productLoadFailed = false
    @Published var notificationDenied = false
    @Published private(set) var failedTimerSchedule: UUID?
    @Published var timerReplacement: (() -> Void)?
    @Published var lowBatteryPrompt = false
    @Published var premiumPreviewRequest: PremiumPreviewRequest?
    @Published private var facePreview: FaceConfiguration?
    @Published private var nightPreview = false
    private var clockPreviewEnds: Date?
    @Published private var livePreviewTimer: UUID?
    private var earlyAlertPreviewTimer: UUID?
    private var focusPlanPreview: FocusPlan?
    private var autoAdvancePreview = false
    private let storage: UserDefaults
    private let skipsWelcomePaywall: Bool
    private var canWrite = true
    @Published private var checkingInitialEntitlements = false
    @Published private var welcomePaywallRequested = false
    private var pendingWidgetFeature: PremiumFeature?
    private var entitlementScan = 0
    private var fixtureScheduleFailures = 0
    private(set) var fixturePurchaseFeedback: PurchaseFeedback?
    private var confirmingPreview = false
    private var transactionTask: Task<Void, Never>?
    private var lastChimeHour: Date?
    let demo: Bool
    let isolated: Bool
    let landscapeHint: Bool
    let foldPreview: Bool
    let sound = SoundPlayer()
    let floatingClock = FloatingClock()
    let live = LiveActivityController()
    let clockWeather = ClockWeather()
    private var weatherCarousel = WeatherCarousel()
    var showsClockTemperature: Bool {
        clockInformation.carousel && weatherCarousel.showsTemperature(at: now)
    }
    var fixtureProPrice: String? {
        #if DEBUG
        return isolated ? "$2.99" : nil
        #else
        return nil
        #endif
    }
    static let demoDate: Date = {
        var c = Calendar(identifier: .gregorian); c.timeZone = .current
        return c.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10, minute: 24, second: 36))!
    }()
    var premium: Bool { data.entitlement.hasPro(at: now) }
    private var isWelcomeEligible: Bool {
        canWrite && !Launch.isFree && !skipsWelcomePaywall && !data.firstLaunchPaywallHandled &&
            !data.entitlement.purchasedPro && data.entitlement.trialDays == 0
    }
    var showsWelcomePaywall: Bool {
        guard welcomePaywallRequested else { return false }
        if data.firstLaunchPaywallHandled { return true }
        return !checkingInitialEntitlements && sheet == nil && premiumPreviewRequest == nil &&
            timerReplacement == nil && message == nil && !lowBatteryPrompt
    }
    var isReviewIdle: Bool {
        canWrite && !isolated && !checkingInitialEntitlements && !showsWelcomePaywall && !purchasing
            && sheet == nil && message == nil && premiumPreviewRequest == nil && timerReplacement == nil && !lowBatteryPrompt
            && !completionVisible && data.timer?.isRunning != true && !data.stopwatch.isRunning
            && (screen == .clock || (screen == .focus && !notificationDenied && !timerNotificationFailed))
    }
    var liveActivityAllowed: Bool { premium || (livePreviewTimer != nil && livePreviewTimer == data.timer?.id) }
    var legacyPremiumDaysRemaining: Int {
        guard premium, !data.entitlement.purchasedPro else { return 0 }
        return data.entitlement.remainingDays(at: now)
    }
    var effectiveSettings: ClockSettings {
        var value = data.settings
        if !premium {
            value.flipSound = "off"; value.chime = "off"; value.plan = FocusPlan(); value.alertSound = "bell"
            value.transparentWidget = false
            value.earlyTimerAlert = earlyAlertPreviewTimer != nil && earlyAlertPreviewTimer == data.timer?.id
            if value.nightMode == "auto" { value.nightMode = "off" }
        }
        return value
    }
    var configuration: FaceConfiguration {
        var value = data.face
        if effectiveSettings.isNight(at: now) || (!premium && nightPreview) {
            value.faceID = "night"; value.foreground = nil; value.background = nil
            if !premium { value.font = .mono }
        } else if !premium {
            value.faceID = facePreview?.faceID ?? Face.find(value.faceID).fallbackID
            value.font = facePreview?.font ?? .mono
            value.foreground = facePreview?.foreground
            value.background = facePreview?.background
        }
        return value
    }
    var face: Face { Face.find(configuration.faceID) }
    let timerPresets = [30, 60, 90, 180, 300, 600, 900, 1500, 1800, 3600]
    var hasActiveTimer: Bool { data.timer?.isActive == true }
    var timerNotificationFailed: Bool { failedTimerSchedule != nil && failedTimerSchedule == data.timer?.id && data.timer?.isRunning == true }
    private var proID: String { Bundle.main.object(forInfoDictionaryKey: "FlipClockProProductID") as? String ?? "com.hgsldswk.flipclock.pro" }
    private var legacyTrialID: String { Bundle.main.object(forInfoDictionaryKey: "FlipClockTrialProductID") as? String ?? "com.hgsldswk.flipclock.trial" }
    var todayMinutes: Int { data.stats.todayMinutes(now: now) }

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        demo = Launch.supportsFixtures && arguments.contains("-demo")
        let fixtures = ["-ui-testing", "-paid-mode", "-paywall", "-first-paywall", "-expired", "-legacy-trial", "-premium", "-focus", "-picker", "-share", "-settings", "-milestone", "-face", "-landscape-hint", "-fold-preview", "-saved-presets", "-commerce-result", "-fresh-offline", "-short-timer", "-schedule-failure", "-widget-link", "-countdown"]
        isolated = Launch.supportsFixtures && (demo || arguments.contains { fixtures.contains($0) })
        skipsWelcomePaywall = Launch.supportsFixtures && arguments.contains("-skip-first-paywall")
        landscapeHint = Launch.supportsFixtures && arguments.contains("-landscape-hint")
        foldPreview = Launch.supportsFixtures && arguments.contains("-fold-preview")
        let suite = "com.hgsldswk.flipclock.fixtures"
        storage = isolated ? UserDefaults(suiteName: suite)! : Store.defaults
        if isolated && (arguments.contains("-reset") || demo) { storage.removePersistentDomain(forName: suite) }
        clockInformation = ClockInformationSettings.load(from: storage)
        var loadError = false
        do { data = try Store.load(from: storage) } catch { data = AppData(); canWrite = false; loadError = true }
        now = demo ? Self.demoDate : Date()
        if !Launch.isFree && data.entitlement.trialDays > 0 && data.entitlement.proStartedAt == nil {
            data.entitlement.proStartedAt = now
        }
        checkingInitialEntitlements = !Launch.isFree && (!isolated || arguments.contains("-widget-link"))
        if isolated {
            if let i = arguments.firstIndex(of: "-commerce-result"), arguments.indices.contains(i + 1) {
                fixturePurchaseFeedback = PurchaseFeedback(rawValue: arguments[i + 1])
            }
            if demo {
                data = AppData(); data.entitlement = Entitlement(firstOpen: now, purchasedPro: true)
                let c = Calendar.current
                for day in 0..<6 {
                    let start = c.startOfDay(for: c.date(byAdding: .day, value: -day, to: now)!)
                    data.stats.records.append(FocusRecord(id: UUID(), startedAt: start, duration: 6000, completed: true))
                }
            }
            if arguments.contains("-expired") || arguments.contains("-legacy-trial") {
                let start = arguments.contains("-expired") ? now.addingTimeInterval(-31 * 86400) : now
                data.entitlement = Entitlement(firstOpen: start, proStartedAt: start, trialDays: Entitlement.legacyTrialDays)
            } else if arguments.contains("-premium") {
                data.entitlement.purchasedPro = true
            }
            if let i = arguments.firstIndex(of: "-face"), arguments.indices.contains(i + 1), Face.all.contains(where: { $0.id == arguments[i + 1] }) { data.face.faceID = arguments[i + 1] }
            if arguments.contains("-picker") { sheet = .picker }
            if arguments.contains("-share") { sheet = .share }
            if arguments.contains("-settings") { sheet = .settings }
            if arguments.contains("-paywall") { sheet = .paywall }
            if arguments.contains("-saved-presets") { data.presetSeconds = [120, 240, 360, 420, 480] }
            if arguments.contains("-countdown") {
                data.settings.countdownTitle = "EXAM"; data.settings.countdownDate = now.addingTimeInterval(32 * 86400)
            }
            if arguments.contains("-schedule-failure") { fixtureScheduleFailures = 1 }
            if arguments.contains("-short-timer") {
                var timer = FocusTimer()
                timer.start(duration: 2, now: now)
                data.timer = timer
            }
            if arguments.contains("-focus") {
                var timer = FocusTimer(); timer.kind = .pomodoro; timer.round = 2; timer.start(duration: 1104, now: now); data.timer = timer; screen = .focus
            }
            if arguments.contains("-milestone") { milestones = ["hours-100"]; completionVisible = true; screen = .focus }
            if let i = arguments.firstIndex(of: "-clipboard-code"), arguments.indices.contains(i + 1) { UIPasteboard.general.string = arguments[i + 1] }
        }
        NotificationScheduler.shared.enabled = !isolated
        if loadError { message = L.t("数据暂时无法读取，原始数据已保留。请关闭后重试。") }
        if hasActiveTimer { screen = .focus }
        if isolated && arguments.contains("-widget-link") {
            handleURL(URL(string: "flipclock://widget/lockScreenWidget")!)
        }
        if data.entitlement.purchasedPro || data.entitlement.trialDays > 0 {
            data.firstLaunchPaywallHandled = true
        }
        persist()
    }
    deinit { transactionTask?.cancel() }
    func start() async {
        OrientationController.apply(data.settings.orientation)
        if !isolated { NotificationScheduler.shared.install() }
        if !isolated && !Launch.isFree {
            if transactionTask == nil {
                transactionTask = Task { [weak self] in
                    for await verification in StoreKit.Transaction.updates {
                        guard let self, !Task.isCancelled else { return }
                        if case .verified(let transaction) = verification, [proID, legacyTrialID].contains(transaction.productID) {
                            await refreshEntitlements(observed: transaction); await transaction.finish()
                        }
                    }
                }
            }
            await refreshEntitlements()
        }
        guard !Task.isCancelled else { return }
        checkingInitialEntitlements = false
        if let feature = pendingWidgetFeature {
            pendingWidgetFeature = nil
            openWidgetFeature(feature, fromWidget: true)
        }
        if isolated {
            updateWelcomePaywall()
            return
        }
        let notificationSettings = await UNUserNotificationCenter.current().notificationSettings()
        notificationDenied = notificationSettings.authorizationStatus == .denied
        tick(Date()); reschedule(); live.sync(timer: data.timer, now: now, allowed: liveActivityAllowed)
    }
    private func updateWelcomePaywall() {
        guard canWrite, !data.firstLaunchPaywallHandled else { return }
        welcomePaywallRequested = isWelcomeEligible
        if data.entitlement.purchasedPro || data.entitlement.trialDays > 0 {
            markWelcomeShown()
        }
    }
    func markWelcomeShown() {
        guard !data.firstLaunchPaywallHandled else { return }
        data.firstLaunchPaywallHandled = true
        persist()
    }
    func closeWelcome() {
        welcomePaywallRequested = false
    }
    func handleURL(_ url: URL) {
        guard url.scheme == "flipclock" else { return }
        pendingWidgetFeature = nil; timerReplacement = nil
        sheet = nil; tick(Date())
        if url.host == "widget", let feature = PremiumFeature(rawValue: url.lastPathComponent), feature.isWidget {
            screen = .clock
            if checkingInitialEntitlements && !WidgetSnapshot(data: data, date: now).allows(feature) {
                pendingWidgetFeature = feature
            } else {
                openWidgetFeature(feature, fromWidget: true)
            }
            return
        }
        screen = url.host == "focus" ? (hasActiveTimer ? .focus : .timers) : .clock
    }
    func persist() {
        guard canWrite, !confirmingPreview else { return }
        do { try Store.save(data, to: storage) } catch { message = L.t("保存失败，请稍后重试。") }
        if !isolated { WidgetCenter.shared.reloadAllTimelines() }
    }
    func changeFace(_ change: (inout FaceConfiguration) -> Void) { change(&data.face); persist() }
    func changeClockInformation(_ change: (inout ClockInformationSettings) -> Void) {
        change(&clockInformation)
        clockInformation.save(to: storage)
        if !clockInformation.needsWeather { clockWeather.stop() }
        if !clockInformation.carousel { weatherCarousel.update(enabled: false) }
    }
    func resetWeatherCarousel() { weatherCarousel.update(enabled: false) }
    func changeSettings(_ change: (inout ClockSettings) -> Void) {
        let oldChime = data.settings.chime
        change(&data.settings); persist(); reschedule()
        if oldChime != data.settings.chime && data.settings.chime != "off" && !isolated {
            Task { @MainActor in notificationDenied = !(await NotificationScheduler.shared.requestPermission()); reschedule() }
        }
    }
    @discardableResult func requirePro() -> Bool { if premium { return true }; sheet = .paywall; return false }
    func usePremium(_ feature: PremiumFeature, perform: @escaping (Bool) -> Bool) {
        if premium { _ = perform(false); return }
        guard canWrite else { message = L.t("保存失败，请稍后重试。"); return }
        guard data.canPreview(feature) else { sheet = .paywall; return }
        premiumPreviewRequest = PremiumPreviewRequest(feature: feature, perform: perform)
    }
    func confirmPremiumPreview(_ request: PremiumPreviewRequest) {
        premiumPreviewRequest = nil
        if premium { _ = request.perform(false); return }
        guard canWrite, data.canPreview(request.feature) else { return }
        confirmingPreview = true
        let performed = request.perform(true)
        confirmingPreview = false
        if performed { data.markPreviewUsed(request.feature) }
        persist()
    }
    func selectFace(_ face: Face) {
        if face.free {
            clearClockPreview()
            changeFace { $0.faceID = face.id; $0.foreground = nil; $0.background = nil }
        } else {
            customizeFace(.theme) { $0.faceID = face.id; $0.foreground = nil; $0.background = nil }
        }
    }
    func customizeFace(_ feature: PremiumFeature, change: @escaping (inout FaceConfiguration) -> Void) {
        usePremium(feature) { [self] preview in
            nightPreview = false
            if preview {
                var candidate = facePreview ?? configuration; change(&candidate); facePreview = candidate
                clockPreviewEnds = now.addingTimeInterval(45)
            } else { changeFace(change) }
            return true
        }
    }
    func customizeSetting(_ feature: PremiumFeature, change: @escaping (inout ClockSettings) -> Void) {
        usePremium(feature) { [self] preview in
            if preview {
                var candidate = effectiveSettings; change(&candidate)
                switch feature {
                case .flipSound: sound.flip(settings: candidate, night: false, premium: true)
                case .alertSound: sound.alert(settings: candidate)
                case .chime: sound.chime(settings: candidate, now: now)
                case .scheduledNight:
                    nightPreview = true; clockPreviewEnds = now.addingTimeInterval(45)
                default: return false
                }
            } else { changeSettings(change) }
            return true
        }
    }
    func clearClockPreview() { facePreview = nil; nightPreview = false; clockPreviewEnds = nil }

    func resetFaceColors() {
        facePreview?.foreground = nil; facePreview?.background = nil
        if premium { changeFace { $0.foreground = nil; $0.background = nil } }
    }
    func selectFont(_ font: DigitFont) {
        if font == .mono {
            facePreview?.font = .mono
            if premium { changeFace { $0.font = .mono } }
        } else { customizeFace(.font) { $0.font = font } }
    }

    func savePreset(_ seconds: Int, replacing previous: Int?) {
        guard canWrite, CountdownDuration.range.contains(seconds), !data.presetSeconds.contains(seconds) else { return }
        if let previous {
            guard let index = data.presetSeconds.firstIndex(of: previous) else { return }
            data.presetSeconds[index] = seconds
        } else {
            guard data.canAddPreset(premium: premium) || requirePro() else { return }
            data.presetSeconds.insert(seconds, at: 0)
        }
        persist()
    }
    func removePreset(_ seconds: Int) {
        guard canWrite else { return }
        data.presetSeconds.removeAll { $0 == seconds }; persist()
    }
    func openWidgetFeature(_ feature: PremiumFeature, fromWidget: Bool = false) {
        guard feature.isWidget else { return }
        now = Date()
        if fromWidget && WidgetSnapshot(data: data, date: now).allows(feature) { return }
        usePremium(feature) { [self] preview in
            if preview { data.widgetPreviewEnds[feature.rawValue] = now.addingTimeInterval(WidgetSnapshot.previewDuration) }
            if feature == .transparentWidget, !preview { changeSettings { $0.transparentWidget = true } }
            if !fromWidget { sheet = .help }
            if preview { message = L.t("小组件预览已开启，会自动结束。请从系统小组件库添加。") }
            return true
        }
    }
    func tick(_ date: Date) {
        let previous = now
        let wasShowingTemperature = showsClockTemperature
        now = demo ? Self.demoDate : date
        weatherCarousel.update(
            enabled: !isolated && screen == .clock && sheet == nil && !showsWelcomePaywall
                && clockInformation.carousel && clockWeather.visible(at: now) != nil,
            at: now
        )
        let showingTemperature = showsClockTemperature
        if let clockPreviewEnds, now >= clockPreviewEnds { clearClockPreview() }
        if let timer = data.timer, timer.isFinished(now: now) { finishTimer() }
        let clockFlipped = screen == .clock && (
            wasShowingTemperature != showingTemperature ||
            (!showingTemperature && Calendar.current.component(.minute, from: previous) != Calendar.current.component(.minute, from: now))
        )
        let timerFlipped = screen == .focus && data.timer?.isRunning == true && data.timer?.remaining(now: previous) != data.timer?.remaining(now: now)
        if !isolated && sheet == nil && !face.isNixie && (clockFlipped || timerFlipped) {
            sound.flip(settings: effectiveSettings, night: effectiveSettings.isNight(at: now), premium: premium)
        }
        let c = Calendar.current
        if c.component(.minute, from: now) == 0 && c.component(.second, from: now) <= 1,
           effectiveSettings.chimeWindow.contains(c.component(.hour, from: now)), !effectiveSettings.isNight(at: now), premium {
            let hour = c.dateInterval(of: .hour, for: now)?.start
            if lastChimeHour != hour { lastChimeHour = hour; sound.chime(settings: effectiveSettings, now: now) }
        }
        if data.entitlement.trialDays > 0, now >= data.entitlement.trialEnd, !premium, !data.expiryNoticeShown {
            data.expiryNoticeShown = true; persist(); timerChanged()
            message = L.t("高级权益已结束，设置和专注记录仍保存在本机。")
        }
    }
    private func startDifferentTimer(_ start: @escaping () -> Void) {
        guard canWrite else { return }
        tick(Date())
        if hasActiveTimer { timerReplacement = start }
        else { start() }
    }

    func keepCurrentTimer() {
        timerReplacement = nil
        if hasActiveTimer { sheet = nil; screen = .focus }
    }

    func startPomodoro() {
        startDifferentTimer { [weak self] in
            self?.startPomodoro(previewPlan: nil, previewAutoAdvance: false)
        }
    }
    private func startPomodoro(previewPlan: FocusPlan?, previewAutoAdvance: Bool) {
        guard canWrite else { return }; tick(Date()); recordPartial()
        focusPlanPreview = previewPlan; autoAdvancePreview = previewAutoAdvance
        var timer = FocusTimer(); timer.kind = .pomodoro; timer.start(duration: (previewPlan ?? effectiveSettings.plan).duration(.focus), now: now)
        data.timer = timer; screen = .focus; completionVisible = false; milestones = []; persist(); timerChanged(requestPermission: true)
    }
    func tryFocusPlan(_ plan: FocusPlan) {
        startDifferentTimer { [weak self] in
            guard let self else { return }
            self.usePremium(.focusPlan) { [self] preview in
                if !preview { self.changeSettings { $0.plan = plan } }
                self.sheet = nil; self.startPomodoro(previewPlan: preview ? plan : nil, previewAutoAdvance: false)
                return true
            }
        }
    }
    func tryAutoAdvance() {
        if premium { changeSettings { $0.plan.autoStart = true }; return }
        startDifferentTimer { [weak self] in
            guard let self else { return }
            self.usePremium(.autoAdvance) { [self] preview in
                if !preview { self.changeSettings { $0.plan.autoStart = true }; return true }
                self.sheet = nil; self.startPomodoro(previewPlan: nil, previewAutoAdvance: true)
                return true
            }
        }
    }
    func startCountdown(seconds: Int) {
        guard CountdownDuration.range.contains(seconds) else { return }
        startDifferentTimer { [weak self] in
            guard let self else { return }
            tick(Date()); recordPartial()
            focusPlanPreview = nil; autoAdvancePreview = false
            var timer = FocusTimer(); timer.start(duration: TimeInterval(seconds), now: now); data.timer = timer
            screen = .focus; completionVisible = false; milestones = []; persist(); timerChanged(requestPermission: true)
        }
    }
    func toggleTimer() {
        guard canWrite else { return }; tick(Date())
        guard var timer = data.timer else { return }
        guard !completionVisible else { return }
        if timer.isRunning { recordPartial(); timer.pause(now: now) }
        else { timer.resume(now: now); timer.startedAt = now }
        data.timer = timer; persist(); timerChanged()
    }
    private func recordPartial(until: Date? = nil, completed: Bool = false) {
        guard let timer = data.timer, timer.kind == .pomodoro, timer.phase == .focus, timer.isRunning, let start = timer.startedAt else { return }
        let end = min(until ?? now, timer.endAt ?? now)
        let duration = max(0, end.timeIntervalSince(start))
        if duration > 0 { data.stats.records.append(FocusRecord(id: UUID(), startedAt: start, duration: duration, completed: completed)) }
        data.timer?.startedAt = end
    }
    private func finishTimer() {
        guard canWrite, var timer = data.timer else { return }
        let completedAt = timer.endAt ?? now
        recordPartial(until: timer.endAt, completed: true)
        if timer.kind == .pomodoro && timer.phase == .focus && premium {
            milestones = data.stats.claimMilestones(now: now)
        }
        completionVisible = true
        if timer.kind == .pomodoro {
            let auto = effectiveSettings.plan.autoStart || autoAdvancePreview
            autoAdvancePreview = false
            timer.next(plan: nextFocusPlan(after: timer), now: now, startImmediately: auto)
            if auto && milestones.isEmpty { completionVisible = false }
            data.timer = timer
        } else { timer.stop(); data.timer = timer }
        persist(); timerChanged()
        if !isolated { CoreReview.shared.record(at: completedAt) }
        if !isolated && UIApplication.shared.applicationState == .active { sound.alert(settings: effectiveSettings) }
    }
    func nextPhase() {
        if completionVisible { completionVisible = false; if data.timer?.isPaused == true { toggleTimer() }; return }
        recordPartial()
        if var timer = data.timer, timer.kind == .pomodoro {
            autoAdvancePreview = false
            timer.next(plan: nextFocusPlan(after: timer), now: now, startImmediately: true); data.timer = timer
        }
        else { data.timer = nil; screen = .timers }
        persist(); timerChanged()
    }
    private func nextFocusPlan(after timer: FocusTimer) -> FocusPlan {
        if timer.phase == .longBreak { focusPlanPreview = nil }
        return premium ? effectiveSettings.plan : (focusPlanPreview ?? effectiveSettings.plan)
    }
    func endTimer() {
        recordPartial(); data.timer = nil; focusPlanPreview = nil; autoAdvancePreview = false
        completionVisible = false; screen = .clock; persist(); timerChanged()
    }
    func adjustTimer(seconds: Int) {
        guard canWrite, CountdownDuration.range.contains(seconds) else { return }
        tick(Date())
        guard let timer = data.timer, !completionVisible else { return }
        let apply = { [self] (_: Bool) -> Bool in
            tick(Date())
            guard var current = data.timer, current.id == timer.id, !completionVisible else { return false }
            recordPartial(); let paused = current.isPaused
            current.start(duration: TimeInterval(seconds), now: now)
            if paused { current.pause(now: now) }
            if livePreviewTimer == timer.id { livePreviewTimer = current.id }
            if earlyAlertPreviewTimer == timer.id { earlyAlertPreviewTimer = current.id }
            data.timer = current; persist(); timerChanged()
            return true
        }
        if timer.kind == .pomodoro { usePremium(.timerAdjustment, perform: apply) }
        else { _ = apply(false) }
    }
    func addLap() {
        usePremium(.lap) { [self] _ in
            guard data.stopwatch.isRunning else { return false }
            data.stopwatch.lap(now: now); persist(); return true
        }
    }
    func showLiveActivity() {
        if !premium && !data.canPreview(.liveActivity) { sheet = .paywall; return }
        guard isolated || ActivityAuthorizationInfo().areActivitiesEnabled else {
            message = L.t("请在系统设置中允许实时活动。")
            return
        }
        usePremium(.liveActivity) { [self] preview in
            guard let timer = data.timer, timer.isRunning || timer.isPaused else { return false }
            if preview { livePreviewTimer = timer.id }
            timerChanged()
            return true
        }
    }
    func enableEarlyAlert() {
        if !premium && !data.canPreview(.earlyAlert) { sheet = .paywall; return }
        usePremium(.earlyAlert) { [self] preview in
            guard let timer = data.timer, timer.rawRemaining(now: Date()) > 60, !notificationDenied else {
                message = L.t("请开启通知，并选择剩余超过 1 分钟的计时。")
                return false
            }
            if preview { earlyAlertPreviewTimer = timer.id }
            else { changeSettings { $0.earlyTimerAlert = true } }
            timerChanged(requestPermission: true)
            return true
        }
    }
    func timerChanged(requestPermission: Bool = false) {
        if !timerNotificationFailed { failedTimerSchedule = nil }
        if !isolated { live.sync(timer: data.timer, now: now, allowed: liveActivityAllowed) }
        if requestPermission && !isolated {
            Task { @MainActor in notificationDenied = !(await NotificationScheduler.shared.requestPermission()); reschedule() }
        } else { reschedule() }
    }
    func reschedule() {
        let timerID = data.timer?.isRunning == true ? data.timer?.id : nil
        if isolated {
            if let timerID, fixtureScheduleFailures > 0 {
                fixtureScheduleFailures -= 1
                failedTimerSchedule = timerID
            } else { failedTimerSchedule = nil }
            return
        }
        var snapshot = data; snapshot.settings = effectiveSettings
        NotificationScheduler.shared.schedule(data: snapshot, now: now) { [weak self] failed in
            guard let self, timerID == data.timer?.id || (timerID == nil && data.timer?.isRunning != true) else { return }
            failedTimerSchedule = failed ? timerID : nil
        }
    }

    func retryTimerNotification() {
        tick(Date())
        if data.timer?.isRunning == true { reschedule() }
    }
    func importCode(_ text: String) {
        guard let face = ShareCode.decode(text) else { message = L.t("未识别出口令，请复制完整表盘口令后重试。"); return }
        if !premium && (!Face.find(face.faceID).free || face.foreground != nil || face.background != nil || face.font != .mono) {
            customizeFace(.theme) { $0 = face }
        } else { clearClockPreview(); data.face = face; persist() }
    }
    func claimReview(progress: CoreReviewProgress, version: String, lastRequestedVersion: String?) -> Bool {
        guard isReviewIdle else { return false }
        var updated = data
        guard ReviewGate.claim(progress: progress, version: version, lastRequestedVersion: lastRequestedVersion,
                               reviewedVersions: &updated.reviewedVersions) else { return false }
        guard (try? Store.save(updated, to: storage)) != nil else { return false }
        data = updated
        return true
    }
    func batteryCheck() {
        guard !isolated, !data.lowBatteryNoticeShown, data.settings.keepAwake else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        if level >= 0 && level < 0.2 && UIDevice.current.batteryState == .unplugged { data.lowBatteryNoticeShown = true; persist(); lowBatteryPrompt = true }
    }
    func loadProducts() async {
        guard !Launch.isFree else { return }
        guard !isolated else { productLoadFailed = true; return }; productLoadFailed = false
        do {
            proProduct = try await Product.products(for: [proID]).first
            productLoadFailed = proProduct == nil
        } catch { proProduct = nil; productLoadFailed = true }
    }
    func purchasePro() async -> PurchaseFeedback? {
        guard !purchasing, !Launch.isFree else { return nil }
        if let fixturePurchaseFeedback { return fixturePurchaseFeedback }
        guard let proProduct else { return nil }
        purchasing = true; defer { purchasing = false }
        do {
            switch try await proProduct.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else { return .unverified }
                await refreshEntitlements(observed: transaction)
                await transaction.finish()
                if data.entitlement.purchasedPro {
                    closeWelcome()
                    sheet = nil
                }
                return nil
            case .pending: return .pending
            case .userCancelled: return nil
            @unknown default: return .purchaseFailed
            }
        } catch { return .purchaseFailed }
    }

    func restore() async -> PurchaseFeedback? {
        guard !purchasing, !Launch.isFree else { return nil }
        if let fixturePurchaseFeedback { return fixturePurchaseFeedback }
        guard !isolated else { return .nothingToRestore }
        purchasing = true; defer { purchasing = false }
        do {
            try await AppStore.sync()
            let found = await refreshEntitlements()
            return found ? .restored : .nothingToRestore
        } catch { return .restoreFailed }
    }

    @discardableResult private func refreshEntitlements(observed: StoreKit.Transaction? = nil) async -> Bool {
        guard !Launch.isFree, !isolated else { return false }
        if welcomePaywallRequested && !data.firstLaunchPaywallHandled { welcomePaywallRequested = false }
        entitlementScan += 1
        let scan = entitlementScan
        var purchased = false
        var legacyPurchaseDate: Date?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            if transaction.productID == proID { purchased = true }
            if transaction.productID == legacyTrialID {
                legacyPurchaseDate = min(legacyPurchaseDate ?? transaction.originalPurchaseDate, transaction.originalPurchaseDate)
            }
        }
        if let observed, observed.productID == proID { purchased = observed.revocationDate == nil }
        if let observed, observed.productID == legacyTrialID, observed.revocationDate == nil {
            legacyPurchaseDate = min(legacyPurchaseDate ?? observed.originalPurchaseDate, observed.originalPurchaseDate)
        }
        let checkedAt = Date()
        let foundLegacy = legacyPurchaseDate.map {
            checkedAt < $0.addingTimeInterval(Double(Entitlement.legacyTrialDays) * 86400)
        } ?? false
        if !Task.isCancelled, scan == entitlementScan {
            if let legacyPurchaseDate { data.entitlement.restoreLegacyTrial(originalPurchaseDate: legacyPurchaseDate) }
            data.entitlement.purchasedPro = purchased
            now = checkedAt; persist(); timerChanged()
            updateWelcomePaywall()
        }
        return purchased || (foundLegacy && data.entitlement.hasPro(at: checkedAt, freePeriod: false))
    }
}
