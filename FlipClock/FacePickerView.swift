import SwiftUI

struct FacePickerView: View {
    @EnvironmentObject private var model: AppModel
    @State private var foregroundDraft: Color?
    @State private var backgroundDraft: Color?
    var body: some View {
        SheetFrame(title: L.t("表盘"), closeIdentifier: "closeFacePicker") {
            ScrollView {
                VStack(spacing: 22) {
                    let strings = ClockFormat.strings(at: model.now, settings: model.configuration)
                    Group {
                        if let design = PhysicalDesign.of(model.face.id) {
                            PhysicalClockView(design: design, digits: PhysicalInfo.digits(hour: strings.hour, minute: strings.minute),
                                              period: strings.period, info: PhysicalInfo(date: PhysicalInfo.words(model.now)),
                                              animated: false)
                                .aspectRatio(PhysicalDesign.canvas.width / PhysicalDesign.canvas.height, contentMode: .fit)
                        } else {
                            ClockPair(first: strings.hour, second: strings.minute, face: model.face,
                                      configuration: model.configuration, period: strings.period, animated: false)
                        }
                    }
                        .frame(height: 180).padding(24)
                        .background(Color(hex: model.configuration.background ?? model.face.background), in: RoundedRectangle(cornerRadius: 22))
                        .accessibilityIdentifier("facePreview")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 16) {
                        ForEach(Face.all) { face in
                            Button { model.selectFace(face) } label: {
                                VStack(spacing: 7) {
                                    HStack(spacing: 3) {
                                        if let design = PhysicalDesign.of(face.id) {
                                            PhysicalClockView(design: design, digits: ["1", "0", "2", "4"], animated: false)
                                                .frame(height: 37).padding(.horizontal, 3).accessibilityHidden(true)
                                        } else if face.isNixie {
                                            NixieDigits(value: "10").frame(width: 49, height: 39).accessibilityHidden(true)
                                        } else {
                                            mini("1", face: face); mini("0", face: face)
                                        }
                                    }.frame(maxWidth: .infinity, minHeight: 68)
                                        .background(Color(hex: face.background), in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(model.configuration.faceID == face.id ? Color.signal : .clear, lineWidth: 2))
                                        .overlay(alignment: .topTrailing) {
                                            if !face.free && !model.premium { Image(systemName: "lock.fill").font(.caption2).padding(5).foregroundStyle(Color(hex: face.ink)) }
                                        }
                                    Text(L.t(face.name)).font(.caption).foregroundStyle(.primary)
                                }
                            }.buttonStyle(.plain).accessibilityIdentifier("face-" + face.id)
                                .accessibilityAddTraits(model.configuration.faceID == face.id ? .isSelected : [])
                        }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        Text(L.t("数字字体")).font(.subheadline).foregroundStyle(.secondary)
                        Picker(L.t("数字字体"), selection: Binding(get: { model.configuration.font }, set: { font in
                            model.selectFont(font)
                        })) { ForEach(DigitFont.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                            .disabled(model.face.isNixie)
                        Toggle(L.t("显示秒"), isOn: faceBinding(\.showSeconds)).accessibilityIdentifier("pickerSeconds")
                        Toggle(L.t("显示日期"), isOn: faceBinding(\.showDate))
                        let canEditColors = model.premium || model.data.canPreview(.colors)
                        if canEditColors {
                            if !model.face.isNixie {
                                ColorPicker(L.t("数字颜色"), selection: colorBinding(foreground: true), supportsOpacity: false)
                            }
                            ColorPicker(L.t("背景颜色"), selection: colorBinding(foreground: false), supportsOpacity: false)
                        }
                        if !model.premium {
                            Button(L.t("应用自定义配色")) {
                                let foreground = foregroundDraft?.hexRGB, background = backgroundDraft?.hexRGB
                                model.customizeFace(.colors) { $0.foreground = foreground; $0.background = background }
                            }.disabled(canEditColors && foregroundDraft == nil && backgroundDraft == nil)
                        }
                        Button(L.t("恢复表盘原色")) {
                            foregroundDraft = nil; backgroundDraft = nil
                            model.resetFaceColors()
                        }
                    }
                }.padding(20).frame(maxWidth: 650).frame(maxWidth: .infinity)
            }.background(Color(uiColor: .systemGroupedBackground))
        }
    }
    private func mini(_ text: String, face: Face) -> some View {
        Text(text).font(.system(size: 20, weight: .bold)).foregroundStyle(Color(hex: face.ink))
            .frame(width: 23, height: 34).background(Color(hex: face.top), in: RoundedRectangle(cornerRadius: 4))
    }
    private func faceBinding(_ key: WritableKeyPath<FaceConfiguration, Bool>) -> Binding<Bool> {
        Binding(get: { model.data.face[keyPath: key] }, set: { value in model.changeFace { $0[keyPath: key] = value } })
    }
    private func colorBinding(foreground: Bool) -> Binding<Color> {
        Binding(get: {
            if !model.premium, let draft = foreground ? foregroundDraft : backgroundDraft { return draft }
            return Color(hex: foreground ? (model.configuration.foreground ?? model.face.ink) : (model.configuration.background ?? model.face.background))
        }, set: { color in
            if model.premium {
                model.changeFace { if foreground { $0.foreground = color.hexRGB } else { $0.background = color.hexRGB } }
            } else if foreground { foregroundDraft = color }
            else { backgroundDraft = color }
        })
    }
}
