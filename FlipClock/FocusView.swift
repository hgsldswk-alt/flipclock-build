import SwiftUI

struct FocusView: View {
    @EnvironmentObject private var model: AppModel
    @Binding var editDuration: Bool
    @State private var minutes = 25
    @State private var countdown = CountdownInput(seconds: 1500)
    @State private var pendingDuration: Int?
    @State private var editingTimerID: UUID?
    private var timer: FocusTimer? { model.data.timer }
    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width > geo.size.height
            if model.completionVisible {
                completion
            } else {
                VStack(spacing: compact ? 8 : 24) {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Text(title).font(.headline).foregroundStyle(Color.signal).accessibilityIdentifier("focusTitle")
                            if timer?.kind == .pomodoro {
                                HStack(spacing: 7) {
                                    ForEach(1...4, id: \.self) { i in
                                        Circle().fill(i <= ((timer?.round ?? 1) - 1) % 4 + 1 ? Color.signal : Color.gray.opacity(0.35)).frame(width: 6, height: 6)
                                    }
                                }.accessibilityHidden(true)
                            }
                        }
                        Spacer()
                    }
                    .padding(.top, compact ? 10 : 45)
                    let cards = ClockFormat.timerCards(timer?.remaining(now: model.now) ?? 0)
                    ClockPair(first: cards[0], second: cards[1], face: model.face, configuration: model.configuration,
                              animated: !model.demo, third: cards.count == 3 ? cards.last : nil)
                        .frame(maxHeight: compact ? 190 : 340).accessibilityElement(children: .ignore)
                        .accessibilityLabel(cards.joined(separator: ":")).accessibilityIdentifier("focusRemaining")
                    HStack(spacing: 8) {
                        Text(cards.count == 3 ? L.t("时 · 分 · 秒") : L.t("分 · 秒"))
                        if let end = timer?.endAt { Text(L.f("%@ 结束", end.formatted(date: .omitted, time: .shortened))) }
                        else { Text(L.t("已暂停")) }
                    }.font(.footnote).opacity(0.6)
                    if !compact { Spacer(minLength: 0) }
                    HStack(spacing: 12) {
                        Button { model.toggleTimer() } label: {
                            Text(timer?.isRunning == true ? L.t("暂停") : L.t("继续")).primaryAction()
                        }.accessibilityIdentifier("toggleTimer")
                        Menu {
                            if timer?.kind == .pomodoro { Button(L.t("跳过这一段")) { model.nextPhase() } }
                            Button(L.t("改时长")) {
                                guard let timer else { return }
                                editingTimerID = timer.id
                                let remaining = max(1, timer.remaining(now: model.now))
                                minutes = max(1, remaining / 60)
                                countdown = CountdownInput(seconds: remaining)
                                editDuration = true
                            }.accessibilityIdentifier("editTimerDuration")
                            if !model.premium {
                                Button(L.t("实时活动")) { model.showLiveActivity() }.accessibilityIdentifier("openLiveActivity")
                                Button(L.t("提前 1 分钟提醒")) { model.enableEarlyAlert() }
                            }
                            Button(L.t("结束计时"), role: .destructive) { model.endTimer() }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 50, height: 50).background(.gray.opacity(0.18), in: Circle())
                        }.accessibilityLabel(L.t("更多计时操作")).accessibilityIdentifier("timerMore")
                    }.frame(maxWidth: 440)
                    Button { model.sheet = .statistics } label: {
                        let today = durationText(model.todayMinutes)
                        Text(model.premium ? L.f("今日专注 %@ · 连续 %d 天", today, model.data.stats.streak(now: model.now)) : L.f("今日专注 %@", today))
                            .font(.footnote).opacity(0.6)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("openStatistics")
                    if model.notificationDenied {
                        Text(L.t("通知已关闭，前台仍会提醒。可在系统设置开启通知。")).font(.caption).foregroundStyle(.secondary)
                    } else if model.timerNotificationFailed {
                        VStack(spacing: 2) {
                            Text(L.t("计时通知未能安排，计时仍在继续。"))
                                .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("timerScheduleError")
                            Button(L.t("重试"), action: model.retryTimerNotification)
                                .frame(minHeight: 44).accessibilityIdentifier("retryTimerNotification")
                        }
                    }
                }.padding(.horizontal, compact ? 60 : 24).padding(.bottom, compact ? 8 : 28)
            }
        }
        .sheet(isPresented: $editDuration, onDismiss: {
            defer { pendingDuration = nil; editingTimerID = nil }
            if let pendingDuration, let editingTimerID, model.data.timer?.id == editingTimerID {
                model.adjustTimer(seconds: pendingDuration)
            }
        }) {
            SheetFrame(title: L.t("改时长"), closeIdentifier: "closeTimerDuration") {
                Form {
                    if timer?.kind == .pomodoro {
                        Stepper(L.f("%d 分钟", minutes), value: $minutes, in: 1...180)
                    } else {
                        CountdownFields(input: $countdown)
                    }
                    let seconds = timer?.kind == .pomodoro ? minutes * 60 : countdown.totalSeconds
                    Button(L.t("应用时长")) { pendingDuration = seconds; editDuration = false }
                        .disabled(seconds == nil).accessibilityIdentifier("applyTimerDuration")
                }.scrollDismissesKeyboard(.interactively)
            }.presentationDetents([.large])
        }
    }
    private var title: String {
        guard let timer else { return L.t("计时结束") }
        return timer.kind == .pomodoro ? L.f("%@ · 第 %d 轮", timer.phase.title, timer.round) : L.t("倒计时")
    }
    private var completion: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "checkmark.circle").font(.system(size: 40)).foregroundStyle(Color.signal).padding(.top, 50)
                Text(L.t("这一段时间，完成了。")).font(.title2).accessibilityIdentifier("timerCompleted")
                Text(L.f("今日专注 %@", durationText(model.todayMinutes))).foregroundStyle(.secondary)
                ForEach(model.milestones, id: \.self) { id in MilestoneView(milestone: id) }
                if timer?.kind == .pomodoro {
                    Button { model.nextPhase() } label: {
                        Text(timer?.isRunning == true ? L.t("返回计时") : L.f("开始%@", timer?.phase.title ?? L.t("专注"))).primaryAction()
                    }
                        .accessibilityIdentifier("nextPhase")
                }
                Button { model.screen = .clock; model.completionVisible = false } label: {
                    Text(L.t("返回时钟")).frame(minHeight: 44).contentShape(Rectangle())
                }
            }.padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
    }
}

func durationText(_ minutes: Int) -> String { L.f("%d 小时 %d 分", minutes / 60, minutes % 60) }

private struct CountdownInput {
    var hours: String
    var minutes: String
    var seconds: String

    init(seconds: Int) {
        hours = String(seconds / 3600)
        minutes = String(seconds / 60 % 60)
        self.seconds = String(seconds % 60)
    }

    var totalSeconds: Int? {
        CountdownDuration.seconds(hours: hours, minutes: minutes, seconds: seconds)
    }
}

private struct CountdownFields: View {
    @Binding var input: CountdownInput

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("自定倒计时")).font(.headline)
            HStack(spacing: 12) {
                field(L.t("小时"), value: $input.hours, id: "countdownHours")
                field(L.t("分钟"), value: $input.minutes, id: "countdownMinutes")
                field(L.t("秒"), value: $input.seconds, id: "countdownSeconds")
            }
            if input.totalSeconds == nil {
                Text(L.t("请输入 1 秒至 3 小时，分钟和秒需小于 60。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func field(_ label: String, value: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).accessibilityHidden(true)
            TextField(label, text: value)
                .keyboardType(.numberPad).textFieldStyle(.roundedBorder).frame(minHeight: 44)
                .accessibilityLabel(label).accessibilityIdentifier(id)
        }.frame(maxWidth: .infinity)
    }
}

private func presetTitle(_ seconds: Int) -> String {
    if seconds.isMultiple(of: 60) && seconds < 3600 { return L.f("%d 分钟", seconds / 60) }
    let pair = ClockFormat.timer(seconds)
    return pair.0 + ":" + pair.1
}

struct TimerPickerView: View {
    @EnvironmentObject private var model: AppModel
    @State private var custom = CountdownInput(seconds: 1200)
    @State private var editedPreset: Int?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(L.t("计时器")).font(.largeTitle.bold()).padding(.top, 50)
                Text(L.t("点一下时长，即刻开始")).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 12) {
                    ForEach(model.timerPresets, id: \.self) { seconds in
                        Button { model.startCountdown(seconds: seconds) } label: {
                            Text(presetTitle(seconds)).font(.headline).frame(maxWidth: .infinity, minHeight: 58)
                                .background(.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
                        }.accessibilityIdentifier("duration-\(seconds)s")
                    }
                }
                CountdownFields(input: $custom)
                let customSeconds = custom.totalSeconds
                Button {
                    if let customSeconds { model.startCountdown(seconds: customSeconds) }
                } label: { Text(L.t("开始自定倒计时")).primaryAction() }
                    .disabled(customSeconds == nil).accessibilityIdentifier("startCustomCountdown")
                HStack {
                    Button {
                        guard let customSeconds else { return }
                        model.savePreset(customSeconds, replacing: editedPreset)
                        editedPreset = nil
                    } label: {
                        Label(L.t(editedPreset == nil ? "保存倒计时预设" : "保存预设修改"), systemImage: "bookmark")
                            .frame(minHeight: 44)
                    }.disabled(customSeconds.map { model.data.presetSeconds.contains($0) } ?? true).accessibilityIdentifier("saveTimerPreset")
                    if editedPreset != nil { Button(L.t("取消")) { editedPreset = nil } }
                }
                if !model.data.presetSeconds.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L.t("已保存的倒计时预设")).font(.headline)
                        ForEach(model.data.presetSeconds, id: \.self) { seconds in
                            HStack {
                                Button { model.startCountdown(seconds: seconds) } label: {
                                    Label(presetTitle(seconds), systemImage: "timer").frame(minHeight: 44)
                                }.accessibilityIdentifier("savedDuration-\(seconds)s")
                                Spacer()
                                Menu {
                                    Button(L.t("编辑预设")) { editedPreset = seconds; custom = CountdownInput(seconds: seconds) }
                                    Button(L.t("删除预设"), role: .destructive) {
                                        model.removePreset(seconds)
                                        if editedPreset == seconds { editedPreset = nil }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                                }.accessibilityLabel(L.t("编辑预设"))
                            }
                        }
                    }
                }
                Button {
                    model.screen = .stopwatch
                    if !model.data.stopwatch.isRunning { model.data.stopwatch.start(now: model.now); model.persist() }
                } label: { Label(L.t("正计时"), systemImage: "stopwatch").frame(maxWidth: .infinity, minHeight: 48) }.accessibilityIdentifier("openStopwatch")
                if model.hasActiveTimer {
                    Button(L.t("返回正在进行的计时")) { model.screen = .focus }.accessibilityIdentifier("returnToTimer")
                }
            }.padding(24).frame(maxWidth: 600).frame(maxWidth: .infinity)
        }.scrollDismissesKeyboard(.interactively)
    }
}

struct StopwatchView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 16) {
                Text(L.t("正计时")).font(.headline).padding(.top, 45)
                let cards = ClockFormat.timerCards(Int(model.data.stopwatch.elapsed(now: model.now)))
                ClockPair(first: cards[0], second: cards[1], face: model.face, configuration: model.configuration,
                          third: cards.count == 3 ? cards.last : nil)
                    .frame(height: min(geo.size.height * 0.42, 320))
                HStack {
                    Button(model.data.stopwatch.isRunning ? L.t("暂停") : L.t("继续")) {
                        if model.data.stopwatch.isRunning { model.data.stopwatch.pause(now: model.now) }
                        else { model.data.stopwatch.start(now: model.now) }; model.persist()
                    }.primaryAction().accessibilityIdentifier("toggleStopwatch")
                    Button { model.addLap() } label: {
                        Text(L.t("计次")).frame(minWidth: 60, minHeight: 48).contentShape(Rectangle())
                    }.disabled(!model.data.stopwatch.isRunning).accessibilityIdentifier("lapStopwatch")
                    Button { model.data.stopwatch.reset(); model.persist() } label: {
                        Text(L.t("重置")).frame(minWidth: 60, minHeight: 48).contentShape(Rectangle())
                    }.accessibilityIdentifier("resetStopwatch")
                }
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(Array(model.data.stopwatch.laps.enumerated()), id: \.offset) { index, elapsed in
                            HStack {
                                Text(L.f("第 %d 次", model.data.stopwatch.laps.count - index)); Spacer()
                                let p = ClockFormat.timer(Int(elapsed))
                                Text(p.0 + ":" + p.1).monospacedDigit()
                            }
                        }
                    }
                }
            }.padding(.horizontal, 24).padding(.bottom, 12)
        }
    }
}
