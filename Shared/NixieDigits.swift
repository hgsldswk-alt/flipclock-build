import SwiftUI

struct NixieDigits: View {
    let value: String
    var animated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let count = max(value.count, 2)
            let height = min(geometry.size.height, geometry.size.width / (CGFloat(count) * 0.53 + CGFloat(count - 1) * 0.065))
            HStack(spacing: height * 0.065) {
                ForEach(Array(value.enumerated()), id: \.offset) { digit in
                    tube(String(digit.element), height: height)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value)
    }

    private func tube(_ digit: String, height: CGFloat) -> some View {
        let width = height * 0.53
        let glass = RoundedRectangle(cornerRadius: width * 0.37)
        let font = Font.system(size: height * 0.54, weight: .ultraLight, design: .monospaced)
        return VStack(spacing: -height * 0.026) {
            ZStack {
                glass.fill(LinearGradient(colors: [Color(hex: "211D19"), Color(hex: "302923"), Color(hex: "171513")],
                                          startPoint: .top, endPoint: .bottom))
                glass.strokeBorder(
                    LinearGradient(colors: [Color(hex: "766A5E"), Color(hex: "423831"), Color(hex: "54483D")],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: max(0.5, width * 0.019)
                )
                HStack {
                    Capsule().fill(.white.opacity(0.13)).frame(width: width * 0.019, height: height * 0.51)
                    Spacer()
                    Capsule().fill(.white.opacity(0.07)).frame(width: width * 0.019, height: height * 0.51)
                }.padding(.horizontal, width * 0.11)
                ZStack {
                    ForEach(["8", "2", "6"], id: \.self) { electrode in
                        Text(electrode).foregroundStyle(Color(hex: "888078").opacity(electrode == digit ? 0.08 : 0.20))
                            .offset(x: width * (electrode == "2" ? -0.078 : electrode == "6" ? 0.078 : 0),
                                    y: height * (electrode == "8" ? 0.027 : -0.022))
                    }
                    Text(digit)
                        .foregroundStyle(LinearGradient(colors: [Color(hex: "FFD19A"), Color(hex: "FF963E"), Color(hex: "DE6426")],
                                                        startPoint: .top, endPoint: .bottom))
                        .contentTransition(.opacity)
                        .animation(animated && !reduceMotion ? .easeInOut(duration: 0.18) : nil, value: digit)
                }.font(font).offset(y: -height * 0.012)
            }.frame(width: width * 0.94, height: height * 0.88)
            RoundedRectangle(cornerRadius: width * 0.075)
                .fill(LinearGradient(stops: [
                    .init(color: Color(hex: "564A3E"), location: 0),
                    .init(color: Color(hex: "8A7B6C"), location: 0.24),
                    .init(color: Color(hex: "3B332C"), location: 0.66),
                    .init(color: Color(hex: "22201E"), location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .frame(width: width, height: height * 0.146)
        }
    }
}
