import SwiftUI

struct ClockToolsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var alarm = DailyAlarm()
    @State private var alarmBusy = false
    @State private var noise = NoiseKind.white
    @State private var noiseMinutes = 30
    @State private var quote = ""

    var body: some View {
        SheetFrame(title: L.t("桌钟工具"), closeIdentifier: "closeClockTools", maxWidth: 600) {
            Form {
                Section(L.t("钟面文字")) {
                    TextField(L.t("钟面文字"), text: $quote)
                        .onChange(of: quote) { _, value in quote = String(value.prefix(60)) }
                    Button(L.t("保存")) {
                        model.changeSettings { $0.clockQuote = quote.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }.disabled(quote == model.data.settings.clockQuote)
                }
                NoiseControls(player: model.sound, kind: $noise, minutes: $noiseMinutes)
                Section {
                    DatePicker(L.t("每日闹钟"), selection: alarmTime, displayedComponents: .hourAndMinute)
                    Picker(L.t("提示音"), selection: $alarm.sound) {
                        Text(L.t("清铃")).tag("bell")
                        Text(L.t("柔和")).tag("soft")
                        Text(L.t("双音")).tag("double")
                    }
                    Button(L.t("保存")) { updateAlarm(alarm) }
                    if model.data.settings.dailyAlarm != nil {
                        Button(L.t("关闭闹钟"), role: .destructive) { updateAlarm(nil) }
                    }
                } header: {
                    Text(L.t("每日闹钟"))
                } footer: {
                    Text(L.t("闹钟通过系统通知播放，受通知、静音和专注模式设置影响。"))
                }.disabled(alarmBusy)
                FloatingClockControls(clock: model.floatingClock)
            }
        }.onAppear {
            quote = model.data.settings.clockQuote
            alarm = model.data.settings.dailyAlarm ?? DailyAlarm()
        }
    }

    private var alarmTime: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: alarm.hour, minute: alarm.minute, second: 0, of: Date()) ?? Date()
        }, set: {
            let components = Calendar.current.dateComponents([.hour, .minute], from: $0)
            alarm.hour = components.hour ?? 7
            alarm.minute = components.minute ?? 0
        })
    }

    private func updateAlarm(_ value: DailyAlarm?) {
        alarmBusy = true
        Task {
            defer { alarmBusy = false }
            do {
                guard try await NotificationScheduler.shared.scheduleDailyAlarm(value) else {
                    model.message = L.t("请在系统设置中允许通知。")
                    return
                }
                model.changeSettings { $0.dailyAlarm = value }
            } catch {
                model.message = L.t("保存失败，请稍后重试。")
            }
        }
    }
}

private struct NoiseControls: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var player: SoundPlayer
    @Binding var kind: NoiseKind
    @Binding var minutes: Int

    var body: some View {
        Section(L.t("白噪音")) {
            Picker(L.t("白噪音"), selection: $kind) {
                ForEach(NoiseKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }.disabled(player.noisePlaying)
            Picker(L.t("自动停止"), selection: $minutes) {
                Text(L.t("关闭")).tag(0)
                ForEach([15, 30, 60], id: \.self) { Text(L.f("%d 分钟", $0)).tag($0) }
            }.disabled(player.noisePlaying)
            Button(player.noisePlaying ? L.t("停止") : L.t("播放")) {
                if player.noisePlaying { player.stopNoise() }
                else {
                    do { try player.playNoise(kind, minutes: minutes) }
                    catch { model.message = L.t("无法播放声音。") }
                }
            }
        }
    }
}

enum NoiseKind: CaseIterable {
    case white, pink, brown

    var title: String {
        switch self {
        case .white: return L.t("白噪音")
        case .pink: return L.t("粉红噪音")
        case .brown: return L.t("棕色噪音")
        }
    }

    var audio: Data {
        let rate: UInt32 = 22050
        let count = rate * 5
        var wav = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { wav.append(contentsOf: $0) }
        }
        append(count * 2 + 36)
        wav.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(rate)
        append(rate * 2)
        append(UInt16(2))
        append(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        append(count * 2)
        var fast = 0.0, slow = 0.0
        for index in 0..<count {
            let sample = Double.random(in: -1...1)
            fast = 0.88 * fast + 0.12 * sample
            slow = 0.994 * slow + 0.006 * sample
            let value: Double
            switch self {
            case .white: value = sample * 0.46
            case .pink: value = sample * 0.22 + fast * 0.48 + slow * 0.30
            case .brown: value = slow * 2.4
            }
            let edge = min(1, Double(min(index, count - 1 - index)) / 200)
            append(Int16(max(-1, min(1, value)) * edge * Double(Int16.max)))
        }
        return wav
    }
}
