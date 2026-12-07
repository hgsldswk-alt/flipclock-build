import SwiftUI
import UIKit

struct ClockInformationSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            ForEach(model.clockInformation.order) { row in
                Toggle(row.title, isOn: self.binding(for: row))
            }
            .onMove { offsets, destination in
                self.model.changeClockInformation { $0.order.move(fromOffsets: offsets, toOffset: destination) }
            }
        }
        .navigationTitle(L.t("钟面信息行"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
    }

    private func binding(for row: ClockInformationRow) -> Binding<Bool> {
        switch row {
        case .date:
            return Binding(get: { self.model.data.face.showDate },
                           set: { enabled in self.model.changeFace { $0.showDate = enabled } })
        case .battery: return setting(\.battery)
        case .weather: return setting(\.weather)
        case .sun: return setting(\.sun)
        }
    }

    private func setting(_ key: WritableKeyPath<ClockInformationSettings, Bool>) -> Binding<Bool> {
        Binding(get: { self.model.clockInformation[keyPath: key] },
                set: { enabled in self.model.changeClockInformation { $0[keyPath: key] = enabled } })
    }
}

enum ClockWeatherText {
    struct Temperature {
        let number: String
        let unit: String
        var formatted: String { number + unit }
    }

    static func temperature(_ celsius: Double, locale: Locale = .current) -> Temperature {
        let fahrenheit = locale.measurementSystem == .us
        let value = Measurement(value: celsius, unit: UnitTemperature.celsius)
            .converted(to: fahrenheit ? .fahrenheit : .celsius).value
        return Temperature(number: value.rounded().formatted(.number.locale(locale).grouping(.never)),
                           unit: fahrenheit ? "°F" : "°C")
    }

    static func time(_ date: Date?, configuration: FaceConfiguration) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        let use24 = ClockFormat.uses24(configuration.format, locale: formatter.locale)
        formatter.setLocalizedDateFormatFromTemplate(use24 ? "Hm" : "hm")
        return formatter.string(from: date)
    }
}

struct ClockInformationRows: View {
    let settings: ClockInformationSettings
    let date: String?
    let seconds: String?
    let snapshot: ClockWeatherSnapshot?
    let forecast: ClockWeatherSnapshot.Day?
    let configuration: FaceConfiguration
    let readBattery: Bool

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(settings.order) { row in self.line(row) }
            }
            Spacer(minLength: 8)
            if let seconds { Text(seconds).monospacedDigit() }
        }
        .font(.subheadline).opacity(0.55)
    }

    @ViewBuilder private func line(_ row: ClockInformationRow) -> some View {
        switch row {
        case .date:
            if let date { Text(date) }
        case .battery:
            if settings.battery && readBattery {
                let level = UIDevice.current.batteryLevel
                if level >= 0 {
                    Label(L.f("电量 %@", Double(level).formatted(.percent.precision(.fractionLength(0)))),
                          systemImage: "battery.\(Int(ceil(level * 4)) * 25)")
                }
            }
        case .weather:
            if settings.weather, let snapshot {
                let current = ClockWeatherText.temperature(snapshot.celsius).formatted
                Label(self.weatherLine(current), systemImage: snapshot.symbol)
                    .font(.caption).lineLimit(1).minimumScaleFactor(0.65)
            }
        case .sun:
            if settings.sun, let forecast, forecast.sunrise != nil || forecast.sunset != nil {
                let sunrise = ClockWeatherText.time(forecast.sunrise, configuration: configuration)
                let sunset = ClockWeatherText.time(forecast.sunset, configuration: configuration)
                Label(L.f("日出 %@ · 日落 %@", sunrise, sunset), systemImage: "sunrise")
                    .font(.caption).lineLimit(1).minimumScaleFactor(0.65)
            }
        }
    }

    private func weatherLine(_ current: String) -> String {
        guard let forecast else { return current }
        let high = ClockWeatherText.temperature(forecast.highCelsius).formatted
        let low = ClockWeatherText.temperature(forecast.lowCelsius).formatted
        let rain = forecast.precipitationChance.formatted(.percent.precision(.fractionLength(0)))
        return L.f("%@ · 高 %@ · 低 %@ · 降雨 %@", current, high, low, rain)
    }
}

struct ClockWeatherAttribution: View {
    let snapshot: ClockWeatherSnapshot
    let cached: Bool

    var body: some View {
        VStack(spacing: 2) {
            if cached {
                Text(L.f("天气缓存 %@", snapshot.observedAt.formatted(.dateTime.month().day().hour().minute())))
                    .font(.caption2)
            }
            Link(destination: snapshot.legalURL) {
                HStack(spacing: 6) {
                    if let mark = UIImage(data: snapshot.mark) {
                        Image(uiImage: mark).resizable().scaledToFit()
                            .frame(height: 16).accessibilityHidden(true)
                    }
                    Text(L.t("天气数据来源")).font(.caption2).underline()
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .foregroundStyle(.black)
                .background(.white, in: Capsule())
                .accessibilityLabel(L.t("Apple Weather 数据来源"))
            }
            .buttonStyle(.plain)
        }
    }
}
