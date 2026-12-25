import SwiftUI
import StoreKit
import UIKit

@MainActor
struct ClockView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var weather: ClockWeather
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var review = CoreReview.shared
    @State private var menuVisible = false
    @State private var hintVisible = false
    @State private var editingDuration = false
    @State private var shift = CGSize.zero
    @State private var lastShift = Date()
    @State private var countedClockSession = false
    @State private var halfOpen = false
    @State private var hasHinge = false
    private let firstTick = ClockFormat.nextSecond(after: Date())
    private var clockBackground: Color { Color(hex: model.configuration.background ?? model.face.background) }

    var body: some View {
        TimelineView(.periodic(from: firstTick, by: 1)) { context in
            GeometryReader { geo in
                ZStack {
                    clockBackground.ignoresSafeArea()
                        .onTapGesture {
                            guard model.screen == .clock else { return }
                            withAnimation(.easeInOut(duration: 0.2)) { menuVisible.toggle() }
                        }
                    if Launch.supportsFixtures { Color.clear.allowsHitTesting(false).modifier(TestProbe(id: "safeAreaProbe")) }
                    Group {
                        switch model.screen {
                        case .clock: clock(size: geo.size, foldTop: halfOpen || model.foldPreview ? FoldLayout.top(in: geo) : nil)
                        case .focus: FocusView(editDuration: $editingDuration)
                        case .timers: TimerPickerView()
                        case .stopwatch: StopwatchView()
                        }
                    }.offset(shift)
                    if model.screen == .clock && model.data.settings.dim > 0 {
                        Color.black.opacity(model.data.settings.dim).ignoresSafeArea().allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if model.screen != .clock {
                        Button { model.screen = .clock } label: {
                            Image(systemName: "clock").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                            .accessibilityLabel(L.t("返回时钟")).accessibilityIdentifier("backToClock")
                            .padding(.horizontal, 6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if menuVisible && UIDevice.current.userInterfaceIdiom != .pad {
                        orientationMenu.padding(.horizontal, 18).padding(.vertical, 12)
                    }
                }
                .overlay(alignment: .bottom) {
                    if menuVisible {
                        ClockMenuView(close: { menuVisible = false })
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .frame(maxHeight: max(0, geo.size.height - 56), alignment: .bottom)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else if hintVisible && model.screen == .clock {
                        Text(L.t("轻点显示菜单")).font(.footnote).opacity(0.4)
                            .padding(.horizontal, 18).padding(.vertical, 12).allowsHitTesting(false)
                    }
                }
                .foregroundStyle(Color(hex: model.configuration.foreground ?? model.face.ink))
                .onChange(of: context.date) { _, date in
                    guard scenePhase == .active else { return }
                    if self.weatherEnabled { self.weather.refresh() }
                    model.tick(date)
                    if model.data.settings.burnIn && date.timeIntervalSince(lastShift) >= 180 {
                        lastShift = date
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 2)) {
                            shift = CGSize(width: CGFloat(Int.random(in: -6...6)), height: CGFloat(Int.random(in: -6...6)))
                        }
                    }
                }
            }
        }
        .modifier(HingeWatcher(hasHinge: $hasHinge, halfOpen: $halfOpen))
        .onChange(of: hasHinge) { _, value in OrientationController.hingeFree = value }
        .statusBarHidden(true).persistentSystemOverlays(.hidden)
        .sheet(item: $model.sheet, onDismiss: updateIdleTimer) { route in
            switch route {
            case .picker: FacePickerView()
            case .share: ShareView()
            case .settings: SettingsView()
            case .paywall: PaywallView()
            case .help: WidgetHelpView()
            case .statistics: StatisticsView()
            case .focusHistory: FullFocusHistoryView()
            case .focusCharts: FocusChartsView()
            case .clockTools: ClockToolsView()
            }
        }
        .alert(L.t("提示"), isPresented: Binding(
            get: { model.message != nil && model.sheet == nil && model.premiumPreviewRequest == nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button(L.t("好")) { model.message = nil }
        } message: { Text(model.message ?? "") }
        .timerReplacementAlert(model, active: model.sheet == nil)
        .premiumPreviewPrompt(model, active: model.sheet == nil)
        .alert(L.t("电量低于 20%，继续常亮？"), isPresented: $model.lowBatteryPrompt) {
            Button(L.t("继续常亮"), role: .cancel) {}
            Button(L.t("关闭常亮")) { model.changeSettings { $0.keepAwake = false } }
        }
        .task {
            updateIdleTimer(); model.batteryCheck()
            lastShift = Date()
            if !model.data.hintShown {
                hintVisible = true; model.data.hintShown = true; model.persist()
                try? await Task.sleep(for: .seconds(3)); hintVisible = false
            }
        }
        .onChange(of: model.sheet) { _, _ in menuVisible = false; updateIdleTimer() }
        .onChange(of: model.screen) { _, _ in menuVisible = false; updateIdleTimer() }
        .onChange(of: model.data.settings.keepAwake) { _, _ in updateIdleTimer() }
        .onChange(of: model.data.settings.burnIn) { _, enabled in if !enabled { shift = .zero } }
        .onChange(of: weatherEnabled && scenePhase == .active, initial: true) { _, active in
            if active { self.weather.refresh(allowAuthorization: true) }
        }
        .onChange(of: model.clockInformation.battery && scenePhase == .active, initial: true) { _, active in
            if active && !self.model.isolated { UIDevice.current.isBatteryMonitoringEnabled = true }
        }
        .task(id: reviewReady) {
            guard reviewReady else { return }
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            guard !Task.isCancelled, reviewReady else { return }
            review.attempt(for: model) { requestReview() }
        }
        .task(id: reviewHome && scenePhase == .active && model.screen == .clock) {
            guard reviewHome, scenePhase == .active, model.screen == .clock, !countedClockSession else { return }
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            guard !Task.isCancelled, reviewHome, scenePhase == .active, model.screen == .clock else { return }
            countedClockSession = true
            CoreReview.shared.record()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.tick(Date()); model.reschedule(); model.batteryCheck()
                if !model.isolated { model.live.sync(timer: model.data.timer, now: model.now, allowed: model.liveActivityAllowed) }
            } else {
                if UIApplication.shared.applicationState == .background { self.model.resetWeatherCarousel() }
                if phase == .background { countedClockSession = false; model.clearClockPreview() }
                model.persist(); model.sound.stop(keepSession: model.floatingClock.active); menuVisible = false
            }
            updateIdleTimer()
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
    private var reviewReady: Bool {
        reviewHome && scenePhase == .active && review.canRequest(reviewedVersions: model.data.reviewedVersions)
    }
    private var reviewHome: Bool {
        model.isReviewIdle && !menuVisible && !hintVisible && !editingDuration
    }
    private var weatherEnabled: Bool { !model.isolated && model.screen == .clock && model.clockInformation.needsWeather }

    private func clock(size: CGSize, foldTop: CGFloat?) -> some View {
        Group {
            if let foldTop {
                ZStack(alignment: .top) {
                    foldBackground
                    clockFace(size: CGSize(width: size.width, height: foldTop))
                        .frame(width: size.width, height: foldTop)
                }
            } else {
                clockFace(size: size)
            }
        }
    }
    private var foldBackground: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { menuVisible.toggle() }
        } label: {
            Rectangle().fill(clockBackground).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private func clockFace(size: CGSize) -> some View {
        let strings = ClockFormat.strings(at: model.now, settings: model.configuration)
        let snapshot = weatherEnabled ? weather.visible(at: model.now) : nil
        let temperature = model.showsClockTemperature ? snapshot.map { ClockWeatherText.temperature($0.celsius) } : nil
        let showWeather = model.clockInformation.weather && snapshot != nil
        let forecast = snapshot?.today(at: model.now)
        let showSun = model.clockInformation.sun && (forecast?.sunrise != nil || forecast?.sunset != nil)
        let vertical = size.height > size.width && !model.landscapeHint
        let side = max(12, min(76, size.width * (vertical ? 0.09 : 0.07)))
        let top = max(12, min(74, size.height * (vertical ? 0.085 : 0.10)))
        let physical = size.width > size.height && !halfOpen && !model.foldPreview ? PhysicalDesign.of(model.face.id) : nil
        return ZStack {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { menuVisible.toggle() }
            } label: {
                Rectangle().fill(clockBackground).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("clockSurface")
            .accessibilityLabel(temperature?.formatted ?? strings.time)
            .accessibilityValue(model.configuration.faceID)
            .accessibilityHint(L.t("轻点显示菜单"))
            if let physical {
                physicalClock(physical, strings: strings, snapshot: snapshot, forecast: forecast)
            } else {
            VStack(spacing: 0) {
                ClockInformationRows(settings: model.clockInformation, date: strings.date, seconds: strings.second,
                                     snapshot: snapshot, forecast: forecast, configuration: model.configuration,
                                     readBattery: !model.isolated)
                    .padding(.horizontal, 28).padding(.top, min(22, top / 2))
                    .frame(minHeight: top, alignment: .top)
                    .allowsHitTesting(false)
                ClockPair(first: temperature?.number ?? strings.hour, second: temperature?.unit ?? strings.minute,
                          face: model.face, configuration: model.configuration, vertical: vertical,
                          period: temperature == nil ? strings.period : nil, animated: !model.demo)
                    .padding(.horizontal, side).allowsHitTesting(false).modifier(TestProbe(id: "clockDigits"))
                VStack(spacing: 4) {
                    clockFooterNotes.allowsHitTesting(false)
                    if let snapshot, showWeather || showSun || model.clockInformation.carousel {
                        ClockWeatherAttribution(snapshot: snapshot, cached: weather.isShowingCache(snapshot, at: model.now))
                    }
                }
                .padding(.horizontal, 28).padding(.bottom, min(22, top / 2))
                .frame(minHeight: top, alignment: .bottom)
            }
            }
        }
    }
    private func physicalClock(_ design: PhysicalDesign, strings: ClockStrings, snapshot: ClockWeatherSnapshot?,
                               forecast: ClockWeatherSnapshot.Day?) -> some View {
        let digits = PhysicalInfo.digits(hour: strings.hour, minute: strings.minute)
        let weatherShown = design.leftStrip != nil && snapshot != nil && (model.clockInformation.weather || model.clockInformation.sun)
        return ZStack(alignment: .bottom) {
            PhysicalClockView(design: design, digits: digits, period: strings.period,
                              info: physicalInfo(design, strings: strings, snapshot: snapshot, forecast: forecast),
                              animated: !model.demo, overscan: 16)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .modifier(TestProbe(id: "clockDigits"))
            VStack(spacing: 2) {
                if design.rightStrip == nil || PhysicalInfo.daysLeft(to: model.data.settings.countdownDate, from: model.now) != nil {
                    clockFooterNotes.allowsHitTesting(false)
                }
                if let snapshot, weatherShown {
                    ClockWeatherAttribution(snapshot: snapshot, cached: weather.isShowingCache(snapshot, at: model.now))
                }
            }
            .foregroundStyle(design.ink)
        }
    }
    private func physicalInfo(_ design: PhysicalDesign, strings: ClockStrings, snapshot: ClockWeatherSnapshot?,
                              forecast: ClockWeatherSnapshot.Day?) -> PhysicalInfo {
        var info = PhysicalInfo()
        let showDate = model.configuration.showDate
        if showDate { info.date = PhysicalInfo.words(model.now) }
        let level = model.clockInformation.battery && !model.isolated ? UIDevice.current.batteryLevel : -1
        if model.clockInformation.weather, let snapshot {
            info.left = [.symbol(snapshot.symbol), .text(ClockWeatherText.temperature(snapshot.celsius).formatted)]
            if let forecast {
                info.left.append(.text("↑" + ClockWeatherText.temperature(forecast.highCelsius).number))
                info.left.append(.text("↓" + ClockWeatherText.temperature(forecast.lowCelsius).number))
            }
        } else if model.clockInformation.sun, let forecast, forecast.sunrise != nil || forecast.sunset != nil {
            info.left = [.symbol("sunrise.fill"), .text(ClockWeatherText.time(forecast.sunrise, configuration: model.configuration)),
                         .symbol("sunset.fill"), .text(ClockWeatherText.time(forecast.sunset, configuration: model.configuration))]
        } else if level >= 0 {
            info.left = [.symbol("battery.100"), .text(Double(level).formatted(.percent.precision(.fractionLength(0))))]
        } else if design.dateStrip == nil {
            info.left = info.date
        }
        let settings = model.data.settings
        if let days = PhysicalInfo.daysLeft(to: settings.countdownDate, from: model.now) {
            info.right = PhysicalInfo.countdown(title: settings.countdownTitle, days: days,
                                                unit: L.t(days == 1 ? "倒数单位一天" : "倒数单位多天"), today: L.t("就是今天"))
        } else if !settings.clockQuote.trimmingCharacters(in: .whitespaces).isEmpty {
            info.right = String(settings.clockQuote.prefix(18)).uppercased().split(separator: " ").map { .text(String($0)) }
        } else if let second = strings.second {
            info.right = [.text(second)]
        } else if design.dateStrip == nil && info.left != info.date {
            info.right = info.date
        }
        return info
    }
    private var clockFooterNotes: some View {
        VStack(spacing: 4) {
            if !model.data.settings.clockQuote.isEmpty {
                Text(model.data.settings.clockQuote).font(.footnote).lineLimit(1).opacity(0.68)
            }
            if model.effectiveSettings.isNight(at: model.now) {
                Text(L.t("夜间 · 报时已静音")).font(.footnote).opacity(0.6)
            }
        }
    }
    private var orientationMenu: some View {
        Menu {
            ForEach(["system", "landscape", "portrait"], id: \.self) { value in
                Button {
                    model.changeSettings { $0.orientation = value }; OrientationController.apply(value)
                } label: {
                    Label(orientationTitle(value), systemImage: model.data.settings.orientation == value ? "checkmark" : "iphone")
                }
            }
        } label: {
            Image(systemName: model.data.settings.orientation == "system" ? "rotate.right" : "lock.rotation")
                .frame(width: 44, height: 44).background(.black.opacity(0.55), in: Circle()).foregroundStyle(.white)
        }.accessibilityLabel(L.t("屏幕方向")).accessibilityIdentifier("orientationMenu")
    }
    private func orientationTitle(_ value: String) -> String {
        value == "system" ? L.t("跟随系统") : (value == "landscape" ? L.t("锁定横屏") : L.t("锁定竖屏"))
    }
    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active && model.sheet == nil && model.data.settings.keepAwake
            && (model.screen == .clock || model.screen == .focus || model.screen == .stopwatch)
    }
}

struct ClockMenuView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicType
    private var narrowMenuFixture: Bool {
        model.isolated && ProcessInfo.processInfo.arguments.contains("-narrow-clock-menu")
    }
    @State private var showMore = false
    let close: () -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            panel.fixedSize(horizontal: false, vertical: true)
            ScrollView { panel }
        }
        .frame(maxWidth: narrowMenuFixture ? 284 : 700)
        .foregroundStyle(.white)
        .accessibilityAction(.escape) { close() }
    }

    private var panel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Face.all) { face in
                            Button { model.selectFace(face) } label: {
                                RoundedRectangle(cornerRadius: 7).fill(Color(hex: face.top)).frame(width: 36, height: 28)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(model.configuration.faceID == face.id ? Color.signal : .white.opacity(0.25), lineWidth: 2))
                                    .overlay { if !face.free && !model.premium { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Color(hex: face.ink)) } }
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .accessibilityLabel(L.t(face.name)).accessibilityIdentifier("quickFace-" + face.id)
                        }
                    }.padding(.leading, 12)
                }
                Button {
                    close(); model.sheet = .picker
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(L.t("更多表盘")).accessibilityIdentifier("openPicker")
            }.background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 16))
            VStack(spacing: 4) {
                if dynamicType.isAccessibilitySize {
                    stackedActions
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { primaryActions(horizontal: true) }
                        stackedActions
                    }
                }
                if showMore {
                    Divider().overlay(.white.opacity(0.25))
                    VStack(alignment: .leading, spacing: 4) {
                        action("分享桌搭", icon: "square.and.arrow.up", id: "openShare", horizontal: false) { model.sheet = .share }
                        action("桌钟工具", icon: "clock", id: "openClockTools", horizontal: false) { model.sheet = .clockTools }
                        PasteButton(payloadType: String.self) { texts in
                            close()
                            if let text = texts.first { model.importCode(text) }
                        }.tint(.gray).frame(minHeight: 44).accessibilityLabel(L.t("粘贴口令")).accessibilityIdentifier("pasteCode")
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                }
            }.padding(6).background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 22))
                .accessibilityElement(children: .contain).accessibilityIdentifier("clockMenuActions")
        }
    }

    private var stackedActions: some View {
        VStack(spacing: 4) { primaryActions(horizontal: false) }
    }

    @ViewBuilder private func primaryActions(horizontal: Bool) -> some View {
        action("番茄钟", icon: "timer", id: "startPomodoro", horizontal: horizontal) { model.startPomodoro() }
        action("计时器", icon: "stopwatch", id: "openTimers", horizontal: horizontal) { model.screen = .timers }
        action("设置", icon: "gearshape", id: "openSettings", horizontal: horizontal) { model.sheet = .settings }
        Button { showMore.toggle() } label: {
            menuLabel("更多操作", icon: showMore ? "chevron.up" : "ellipsis", horizontal: horizontal)
        }.buttonStyle(.plain)
            .accessibilityIdentifier("openMoreClockActions")
    }

    private func action(_ key: String, icon: String, id: String, horizontal: Bool, run: @escaping () -> Void) -> some View {
        Button { close(); run() } label: { menuLabel(key, icon: icon, horizontal: horizontal) }
            .buttonStyle(.plain).accessibilityIdentifier(id)
    }

    private func menuLabel(_ key: String, icon: String, horizontal: Bool) -> some View {
        Label(L.t(key), systemImage: icon)
            .font(.subheadline).fixedSize(horizontal: horizontal, vertical: true)
            .padding(.horizontal, 8)
            .frame(maxWidth: horizontal ? nil : .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

struct HingeWatcher: ViewModifier {
    @Binding var hasHinge: Bool
    @Binding var halfOpen: Bool
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, new in
                hasHinge = new.hinge != nil
                halfOpen = new.hinge?.status == .partiallyOpen
            }
        } else {
            content
        }
    }
}
struct TestProbe: ViewModifier {
    let id: String
    func body(content: Content) -> some View {
        if Launch.supportsFixtures { content.accessibilityElement(children: .ignore).accessibilityIdentifier(id) }
        else { content.accessibilityHidden(true) }
    }
}
enum FoldLayout {
    static func top(in geo: GeometryProxy) -> CGFloat {
        if #available(iOS 27.1, *) {
            let fold = geo.reservedRegions(kind: .division).first { $0.isActive && $0.frame.width >= $0.frame.height }
            if let fold, fold.frame.minY > geo.size.height * 0.25 { return fold.frame.minY }
        }
        let i = geo.safeAreaInsets
        return ((geo.size.height + i.top + i.bottom) / 2 - i.top).rounded()
    }
}
