import SwiftUI
import UIKit
import Charts

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var restoreFeedback: PurchaseFeedback?
    @State private var planDraft = FocusPlan()
    var body: some View {
        SheetFrame(title: L.t("设置"), closeIdentifier: "closeSettings", maxWidth: 600) {
            Form {
                if !Launch.isFree && !model.data.entitlement.purchasedPro {
                    Section {
                        Button { model.sheet = .paywall } label: {
                            PremiumUpgradeCard(legacyDays: model.legacyPremiumDaysRemaining)
                        }.buttonStyle(.plain).accessibilityIdentifier("openPaywall")
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    }
                }
                Section(L.t("时钟")) {
                    Picker(L.t("时间格式"), selection: Binding(get: { model.data.face.format }, set: { value in model.changeFace { $0.format = value } })) {
                        ForEach(TimeFormat.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.pickerStyle(.menu).accessibilityIdentifier("timeFormat")
                    Toggle(L.t("显示秒"), isOn: face(\.showSeconds))
                    Toggle(L.t("显示日期"), isOn: face(\.showDate))
                    NavigationLink(L.t("钟面信息行")) { ClockInformationSettingsView() }
                    Toggle(L.t("轮播时间和温度"), isOn: Binding(
                        get: { self.model.clockInformation.carousel },
                        set: { enabled in self.model.changeClockInformation { $0.carousel = enabled } }
                    ))
                    Toggle(L.t("显示上午 / 下午"), isOn: face(\.showPeriod))
                    if !ClockFormat.uses24(model.data.face.format, locale: .current) {
                        Toggle(L.t("小时不补 0（7:30）"), isOn: face(\.hideLeadingZero)).accessibilityIdentifier("hideLeadingZero")
                    }
                    Toggle(L.t("屏幕常亮"), isOn: setting(\.keepAwake))
                    Toggle(L.t("防烧屏微移"), isOn: setting(\.burnIn))
                    VStack(alignment: .leading) {
                        HStack { Text(L.t("时钟调暗")); Spacer(); Text(model.data.settings.dim, format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary) }
                        Slider(value: setting(\.dim), in: 0...0.8).accessibilityLabel(L.t("时钟调暗")).accessibilityIdentifier("clockDim")
                    }
                }
                Section {
                    Toggle(L.t("倒数日"), isOn: Binding(
                        get: { model.data.settings.countdownDate != nil },
                        set: { on in model.changeSettings { $0.countdownDate = on ? Calendar.current.date(byAdding: .day, value: 30, to: Date()) : nil } }
                    )).accessibilityIdentifier("countdownOn")
                    if model.data.settings.countdownDate != nil {
                        TextField(L.t("倒数日名称"), text: Binding(
                            get: { model.data.settings.countdownTitle },
                            set: { value in model.changeSettings { $0.countdownTitle = String(value.prefix(10)) } }
                        )).accessibilityIdentifier("countdownTitle")
                        DatePicker(L.t("目标日期"), selection: Binding(
                            get: { model.data.settings.countdownDate ?? Date() },
                            set: { value in model.changeSettings { $0.countdownDate = value } }
                        ), displayedComponents: .date)
                    }
                } footer: { Text(L.t("显示在机场看板和午夜航班表盘的翻牌条上")) }
                Section(L.t("声音")) {
                    Picker(L.t("翻页声"), selection: premiumChoice(\.flipSound, feature: .flipSound, freeValue: "off")) {
                        Text(L.t("关闭")).tag("off"); Text(L.t("机械")).tag("mechanical")
                        Text(L.t("轻木")).tag("wood"); Text(L.t("纸片")).tag("paper")
                    }
                    if model.premium { volume("翻页声音量", key: \.flipVolume) }
                    Picker(L.t("提示音"), selection: premiumChoice(\.alertSound, feature: .alertSound, freeValue: "bell")) {
                        Text(L.t("清铃")).tag("bell"); Text(L.t("柔和")).tag("soft"); Text(L.t("双音")).tag("double")
                    }
                    volume("提示音量", key: \.alertVolume)
                    Toggle(L.t("只震动"), isOn: setting(\.vibrateOnly))
                    Toggle(L.t("提示音跟随静音键"), isOn: setting(\.respectSilent))
                    if model.premium { Toggle(L.t("提前 1 分钟提醒"), isOn: setting(\.earlyTimerAlert)) }
                    Button(L.t("试听提示音")) { model.sound.alert(settings: model.effectiveSettings) }
                }
                Section {
                    Picker(L.t("整点报时"), selection: premiumChoice(\.chime, feature: .chime, freeValue: "off")) {
                        Text(L.t("关闭")).tag("off"); Text(L.t("提示音")).tag("sound"); Text(L.t("语音")).tag("voice")
                    }
                    if model.effectiveSettings.chime != "off" {
                        hourPicker("报时开始", key: \.chimeWindow.start)
                        hourPicker("报时结束", key: \.chimeWindow.end)
                    }
                } footer: { Text(L.t("后台报时使用通知提示音，语音仅在前台播放。通知声音由系统音量控制。")) }
                Section(L.t("夜间")) {
                    Picker(L.t("夜间模式"), selection: premiumChoice(\.nightMode, feature: .scheduledNight, freeValue: "manual", additionalFreeValue: "off")) {
                        Text(L.t("关闭")).tag("off"); Text(L.t("手动开启")).tag("manual"); Text(L.t("定时自动")).tag("auto")
                    }
                    if model.effectiveSettings.nightMode == "auto" {
                        hourPicker("夜间开始", key: \.nightWindow.start)
                        hourPicker("夜间结束", key: \.nightWindow.end)
                    }
                }
                Section(L.t("番茄钟")) {
                    if model.premium {
                        planControls(focus: setting(\.plan.focus), shortBreak: setting(\.plan.shortBreak), longBreak: setting(\.plan.longBreak))
                        Toggle(L.t("自动开始下一轮"), isOn: setting(\.plan.autoStart))
                    } else {
                        if model.data.canPreview(.focusPlan) {
                            planControls(focus: $planDraft.focus, shortBreak: $planDraft.shortBreak, longBreak: $planDraft.longBreak)
                        }
                        Button(L.t("开始自定义番茄钟")) { model.tryFocusPlan(planDraft) }
                        Button(L.t("自动开始下一轮")) { model.tryAutoAdvance() }
                    }
                    Text(L.t("每完成 4 轮专注，安排一次长休。")).font(.footnote).foregroundStyle(.secondary)
                    Button(L.t("专注记录")) { model.sheet = .statistics }.accessibilityIdentifier("settingsStatistics")
                }
                Section(L.t("小组件与待机")) {
                    Button(L.t("中号与大号小组件")) { model.openWidgetFeature(.largerWidgets) }
                    Button(L.t("锁屏小组件")) { model.openWidgetFeature(.lockScreenWidget) }
                    Button(L.t("待机 · 专注计时")) { model.openWidgetFeature(.standbyWidget) }
                    if model.premium { Toggle(L.t("透明小组件背景"), isOn: setting(\.transparentWidget)) }
                    else { Button(L.t("透明小组件背景")) { model.openWidgetFeature(.transparentWidget) } }
                    Button(L.t("添加小组件与待机说明")) { model.sheet = .help }.accessibilityIdentifier("widgetHelp")
                }
                if model.notificationDenied {
                    Section {
                        Text(L.t("通知已关闭，前台仍会提醒。可在系统设置开启通知。"))
                        if let url = URL(string: UIApplication.openSettingsURLString) { Link(L.t("打开系统设置"), destination: url) }
                    }
                }
                if !Launch.isFree {
                    Section {
                        Button(L.t("恢复购买")) {
                            Task { restoreFeedback = nil; restoreFeedback = await model.restore() }
                        }.disabled(model.purchasing).accessibilityIdentifier("restorePurchases")
                        if let restoreFeedback {
                            Label(restoreFeedback.text, systemImage: restoreFeedback.symbol).font(.footnote)
                        }
                    }
                }
                Section {
                    if let url = appURL("FlipClockPrivacyURL") { Link(L.t("隐私政策"), destination: url) }
                    if let url = appURL("FlipClockHelpURL") { Link(L.t("帮助与反馈"), destination: url) }
                    Text(L.t("数据仅保存在本机，无账号、无广告。")).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
    private func appURL(_ key: String) -> URL? { (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap(URL.init(string:)) }
    private func face(_ key: WritableKeyPath<FaceConfiguration, Bool>) -> Binding<Bool> {
        Binding(get: { model.data.face[keyPath: key] }, set: { value in model.changeFace { $0[keyPath: key] = value } })
    }
    private func setting<T>(_ key: WritableKeyPath<ClockSettings, T>) -> Binding<T> {
        Binding(get: { model.data.settings[keyPath: key] }, set: { value in
            model.changeSettings { $0[keyPath: key] = value }
        })
    }
    private func premiumChoice(_ key: WritableKeyPath<ClockSettings, String>, feature: PremiumFeature,
                               freeValue: String, additionalFreeValue: String? = nil) -> Binding<String> {
        Binding(get: { model.effectiveSettings[keyPath: key] }, set: { value in
            if value == freeValue || value == additionalFreeValue {
                if feature == .scheduledNight { model.clearClockPreview() }
                model.changeSettings { $0[keyPath: key] = value }
            } else { model.customizeSetting(feature) { $0[keyPath: key] = value } }
        })
    }
    @ViewBuilder private func planControls(focus: Binding<Int>, shortBreak: Binding<Int>, longBreak: Binding<Int>) -> some View {
        Stepper(L.f("专注 %d 分钟", focus.wrappedValue), value: focus, in: 1...180)
        Stepper(L.f("短休 %d 分钟", shortBreak.wrappedValue), value: shortBreak, in: 1...60)
        Stepper(L.f("长休 %d 分钟", longBreak.wrappedValue), value: longBreak, in: 1...90)
    }
    private func volume(_ title: String, key: WritableKeyPath<ClockSettings, Double>) -> some View {
        VStack(alignment: .leading) {
            HStack { Text(L.t(title)); Spacer(); Text(model.data.settings[keyPath: key], format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary) }
            Slider(value: setting(key), in: 0...1).accessibilityLabel(L.t(title))
        }
    }
    private func hourPicker(_ title: String, key: WritableKeyPath<ClockSettings, Int>) -> some View {
        Picker(L.t(title), selection: setting(key)) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) } }
    }
}

struct WidgetHelpView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        SheetFrame(title: L.t("小组件与待机"), closeIdentifier: "closeWidgetHelp") {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    instruction("rectangle.grid.2x2", title: "桌面小组件", detail: "长按桌面空白处，选择编辑与添加小组件，搜索翻页时钟，选择小、中或大号。")
                    if !model.premium {
                        Text(L.t("免费版包含默认小号桌面小组件。"))
                        Button(L.t("中号与大号小组件")) { model.openWidgetFeature(.largerWidgets) }
                        Button(L.t("锁屏小组件")) { model.openWidgetFeature(.lockScreenWidget) }
                        Button(L.t("待机 · 专注计时")) { model.openWidgetFeature(.standbyWidget) }
                        Button(L.t("透明小组件背景")) { model.openWidgetFeature(.transparentWidget) }
                    }
                    instruction("lock", title: "锁屏小组件", detail: "长按锁屏，轻点自定，在小组件区域添加翻页时钟。时间格式跟随 App 设置。")
                    instruction("iphone.gen3.landscape", title: "待机显示", detail: "在系统设置开启待机显示。充电、锁屏并横放 iPhone，长按待机小组件，添加翻页时钟或专注计时。")
                    Text(L.t("小组件按分钟更新，由系统决定刷新时机；系统不支持每秒真翻页。App 内提供完整翻页动画。"))
                    Text(L.t("透明背景由系统决定是否保留。待机的夜间红色由 iOS 自动处理。"))
                    Text(L.t("通知提示音最长 30 秒。后台无法单独调整通知音量，也无法保证只震动或跟随静音设置，请结合系统通知设置使用。"))
                }.padding(24).foregroundStyle(.secondary)
            }
        }
    }
    private func instruction(_ symbol: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(Color.signal).accessibilityHidden(true)
            Text(L.t(title)).font(.title3.bold()).foregroundStyle(.primary)
            Text(L.t(detail))
        }
    }
}

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var exportFile: URL?
    @State private var showExport = false
    @State private var exportError = false
    @State private var fixtureExportFailed = false
    var body: some View {
        SheetFrame(title: L.t("专注记录"), closeIdentifier: "closeStatistics") {
            List {
                LabeledContent(L.t("今日"), value: durationText(model.todayMinutes))
                if model.premium { FocusStatTotals() }
                Section(L.t(model.premium ? "最近专注" : "最近 7 天")) {
                    FocusHistoryRows(full: model.premium, limit: model.premium ? 50 : nil)
                }
                Section {
                    Button(L.t("完整专注记录")) {
                        model.usePremium(.fullHistory) { _ in model.sheet = .focusHistory; return true }
                    }.accessibilityIdentifier("fullFocusHistory")
                    Button(L.t("专注图表与统计")) {
                        model.usePremium(.focusStatistics) { _ in model.sheet = .focusCharts; return true }
                    }.accessibilityIdentifier("focusCharts")
                    Button(L.t("导出专注记录 CSV")) {
                        model.usePremium(.export) { _ in prepareExport() }
                    }.accessibilityIdentifier("exportFocusHistory")
                    if exportError {
                        Text(L.t("导出失败，请稍后重试。")).font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("focusExportError")
                        Button(L.t("重试")) {
                            model.usePremium(.export) { _ in prepareExport() }
                        }.accessibilityIdentifier("retryFocusExport")
                    }
                }
            }
        }.sheet(isPresented: $showExport, onDismiss: {
            if let exportFile { try? FileManager.default.removeItem(at: exportFile.deletingLastPathComponent()) }
            exportFile = nil
        }) {
            if let exportFile { FocusCSVShare(file: exportFile) }
        }
    }
    private func prepareExport() -> Bool {
        exportError = false
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let file = directory.appendingPathComponent("FlipClock-Focus.csv")
        do {
            if model.isolated, ProcessInfo.processInfo.arguments.contains("-csv-failure"), !fixtureExportFailed {
                fixtureExportFailed = true
                throw CocoaError(.fileWriteUnknown)
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try model.data.stats.exportCSV().write(to: file, atomically: true, encoding: .utf8)
            exportFile = file; showExport = true; return true
        } catch {
            try? FileManager.default.removeItem(at: directory)
            exportError = true
            return false
        }
    }
}

struct FullFocusHistoryView: View {
    var body: some View {
        SheetFrame(title: L.t("完整专注记录"), closeIdentifier: "closeFocusHistory") { List { FocusHistoryRows(full: true) } }
    }
}

private struct FocusHistoryRows: View {
    @EnvironmentObject private var model: AppModel
    let full: Bool
    var limit: Int? = nil
    var body: some View {
        let records = model.data.stats.history(now: model.now, full: full)
        ForEach(records.prefix(limit ?? records.count)) { record in
            LabeledContent(record.startedAt.formatted(date: .abbreviated, time: .shortened), value: durationText(Int(record.duration / 60)))
        }
        if records.isEmpty { Text(L.t("完成一段专注后，记录会显示在这里。")).foregroundStyle(.secondary) }
    }
}

private struct FocusStatTotals: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        LabeledContent(L.t("本周"), value: durationText(model.data.stats.weekMinutes(now: model.now)))
        LabeledContent(L.t("累计"), value: durationText(model.data.stats.totalMinutes))
        LabeledContent(L.t("连续天数"), value: L.f("%d 天", model.data.stats.streak(now: model.now)))
    }
}

struct FocusChartsView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        SheetFrame(title: L.t("专注图表与统计"), closeIdentifier: "closeFocusCharts") {
            List {
                Section {
                    Chart(days, id: \.start) { day in
                        BarMark(x: .value(L.t("日期"), day.start, unit: .day),
                                y: .value(L.t("专注分钟数"), model.data.stats.seconds(in: day) / 60))
                            .foregroundStyle(Color.signal)
                    }
                    .frame(height: 170).accessibilityLabel(L.t("专注图表与统计"))
                }
                FocusStatTotals()
            }
        }
    }
    private var days: [DateInterval] {
        let calendar = Calendar.current
        return (-6...0).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: model.now).flatMap { calendar.dateInterval(of: .day, for: $0) }
        }
    }
}

private struct FocusCSVShare: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [file], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
