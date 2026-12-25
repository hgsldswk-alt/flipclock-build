import SwiftUI
import UIKit

struct PhysicalDesign {
    static let canvas = CGSize(width: 1912, height: 880)

    let plate: String
    let tile: String?
    let cards: [CGRect]
    let hinge: CGFloat
    let capHeight: CGFloat
    let ink: Color
    let infoInk: Color
    let edge: Color
    var dateStrip: CGRect? = nil
    var leftStrip: CGRect? = nil
    var rightStrip: CGRect? = nil

    static func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    static func of(_ faceID: String) -> PhysicalDesign? {
        switch faceID {
        case "board":
            return PhysicalDesign(
                plate: "phys_board", tile: "phys_board_tile",
                cards: [rect(141, 207, 499, 661), rect(512, 207, 868, 661), rect(1049, 207, 1402, 661), rect(1413, 207, 1764, 661)],
                hinge: 436, capHeight: 362, ink: Color(hex: "D8D3CF"), infoInk: Color(hex: "DEA522"), edge: Color(hex: "7D7974"),
                dateStrip: rect(150, 50, 1545, 168), leftStrip: rect(78, 721, 866, 825), rightStrip: rect(918, 721, 1842, 825))
        case "rain":
            return PhysicalDesign(
                plate: "phys_rain", tile: nil,
                cards: [rect(60, 46, 464, 848), rect(477, 46, 872, 848), rect(1052, 50, 1443, 838), rect(1458, 52, 1854, 838)],
                hinge: 440, capHeight: 458, ink: Color(hex: "E9B786"), infoInk: Color(hex: "E9B786"), edge: Color(hex: "0E131B"))
        case "flight":
            return PhysicalDesign(
                plate: "phys_flight", tile: "phys_flight_tile",
                cards: [rect(54, 46, 464, 652), rect(477, 46, 874, 652), rect(1052, 48, 1447, 640), rect(1456, 50, 1856, 640)],
                hinge: 343, capHeight: 457, ink: Color(hex: "E0E7F1"), infoInk: Color(hex: "FD8F5A"), edge: Color(hex: "0B1120"),
                leftStrip: rect(78, 721, 866, 825), rightStrip: rect(918, 721, 1842, 825))
        default:
            return nil
        }
    }
}

enum PhysicalFlapGroup: Equatable {
    case text(String)
    case symbol(String)
    case blank(Int)

    var cells: [String] {
        switch self {
        case .text(let value): return value.map(String.init)
        case .symbol(let name): return ["symbol:" + name]
        case .blank(let count): return Array(repeating: "", count: count)
        }
    }
}

struct PhysicalInfo {
    var date: [PhysicalFlapGroup] = []
    var left: [PhysicalFlapGroup] = []
    var right: [PhysicalFlapGroup] = []

    static func digits(hour: String, minute: String) -> [String] {
        let padded = String(repeating: " ", count: max(0, 2 - hour.count)) + hour + minute
        return padded.prefix(4).map { $0 == " " ? "" : String($0) }
    }

    static func daysLeft(to target: Date?, from now: Date, calendar: Calendar = .current) -> Int? {
        guard let target else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: target)).day ?? -1
        return days >= 0 ? days : nil
    }

    static func countdown(title: String, days: Int, unit: String, today: String) -> [PhysicalFlapGroup] {
        let name = title.trimmingCharacters(in: .whitespaces).uppercased()
        var groups: [PhysicalFlapGroup] = name.isEmpty ? [] : name.split(separator: " ").map { .text(String($0)) }
        if days == 0 {
            groups.append(.text(today.uppercased()))
        } else {
            groups.append(.text(String(days)))
            groups.append(.text(unit.uppercased()))
        }
        return groups
    }

    static func words(_ date: Date, locale: Locale = .current) -> [PhysicalFlapGroup] {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        let weekday = formatter.string(from: date)
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return ([weekday] + formatter.string(from: date).split(separator: " ").map(String.init))
            .map { .text($0.uppercased(with: locale).trimmingCharacters(in: CharacterSet(charactersIn: "().,"))) }
    }
}

struct PhysicalClockView: View {
    let design: PhysicalDesign
    let digits: [String]
    var period: String? = nil
    var info = PhysicalInfo()
    var animated = true
    var overscan: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let fill = geo.size.width / max(1, geo.size.height) >= 1.7
            let sx = geo.size.width / PhysicalDesign.canvas.width
            let sy = fill ? geo.size.height / PhysicalDesign.canvas.height : sx
            let height = PhysicalDesign.canvas.height * sy
            ZStack(alignment: .topLeading) {
                Image(design.plate).resizable().frame(width: geo.size.width, height: height)
                ForEach(0..<design.cards.count, id: \.self) { i in
                    card(i, sx: sx, sy: sy)
                }
                if let period, let first = design.cards.first {
                    Text(period).font(.system(size: max(10, 40 * sy), weight: .heavy))
                        .foregroundStyle(design.ink.opacity(0.8))
                        .offset(x: (first.minX + 26) * sx, y: (first.minY + 18) * sy)
                }
                strip(design.dateStrip, info.date, ink: design.ink, sx: sx, sy: sy)
                strip(design.leftStrip, info.left, ink: design.infoInk, sx: sx, sy: sy)
                strip(design.rightStrip, info.right, ink: design.infoInk, sx: sx, sy: sy)
            }
            .frame(width: geo.size.width, height: height, alignment: .topLeading)
            .scaleEffect(fill ? 1 + overscan / max(1, geo.size.width) : 1)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(design.edge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(digits.joined())
    }

    @ViewBuilder private func card(_ i: Int, sx: CGFloat, sy: CGFloat) -> some View {
        let r = design.cards[i]
        if let art = PlateArt.crop(design.plate, r) {
            PlateFlap(value: i < digits.count ? digits[i] : "", art: art, fontName: "HelveticaNeue-CondensedBold",
                      capHeight: design.capHeight * sy, stretch: sx / max(0.001, sy), ink: design.ink,
                      seam: (design.hinge - r.minY) * sy, gap: 9 * sy, animated: animated)
                .frame(width: r.width * sx, height: r.height * sy)
                .offset(x: r.minX * sx, y: r.minY * sy)
        }
    }

    @ViewBuilder private func strip(_ area: CGRect?, _ groups: [PhysicalFlapGroup], ink: Color, sx: CGFloat, sy: CGFloat) -> some View {
        if let area, let tile = design.tile, let art = UIImage(named: tile) {
            let shown = groups.isEmpty ? [PhysicalFlapGroup.blank(area.width > 1200 ? 11 : 9)] : groups
            let cells = shown.map(\.cells)
            let height = area.height
            let width = height * 0.86
            let gap = height * 0.05
            let space = height * 0.62
            let count = CGFloat(cells.reduce(0) { $0 + $1.count })
            let total = count * width + max(0, count - CGFloat(cells.count)) * gap + max(0, CGFloat(cells.count) - 1) * space
            let k = min(1, area.width / max(1, total))
            HStack(spacing: space * k * sx) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, word in
                    HStack(spacing: gap * k * sx) {
                        ForEach(Array(word.enumerated()), id: \.offset) { _, cell in
                            PlateFlap(value: cell, art: art, fontName: "DINCondensed-Bold", capHeight: height * 0.56 * sy,
                                      stretch: k * sx / max(0.001, sy), ink: ink, seam: height * 0.5 * sy, gap: 3 * sy,
                                      animated: animated)
                                .frame(width: width * k * sx, height: height * sy)
                        }
                    }
                }
            }
            .frame(width: area.width * sx, height: area.height * sy)
            .offset(x: area.minX * sx, y: area.minY * sy)
        }
    }
}

@MainActor enum PlateArt {
    private static var cache: [String: UIImage] = [:]

    static func crop(_ plate: String, _ rect: CGRect) -> UIImage? {
        let key = "\(plate) \(rect.minX) \(rect.minY)"
        if let image = cache[key] { return image }
        guard let source = UIImage(named: plate)?.cgImage else { return nil }
        let scale = CGFloat(source.width) / PhysicalDesign.canvas.width
        let area = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        guard let part = source.cropping(to: area) else { return nil }
        let image = UIImage(cgImage: part)
        cache[key] = image
        return image
    }
}

struct PlateFlap: View {
    let value: String
    let art: UIImage
    let fontName: String
    let capHeight: CGFloat
    let stretch: CGFloat
    let ink: Color
    let seam: CGFloat
    let gap: CGFloat
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var old = ""
    @State private var shown: String?
    @State private var topAngle: Double = 0
    @State private var bottomAngle: Double = 90
    @State private var flipping = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let current = shown ?? value
            ZStack {
                half(current, upper: true, width: w, height: h).offset(y: -h / 4)
                half(flipping ? old : current, upper: false, width: w, height: h).offset(y: h / 4)
                if flipping {
                    half(old, upper: true, width: w, height: h)
                        .rotation3DEffect(.degrees(topAngle), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.45)
                        .offset(y: -h / 4).zIndex(2)
                    half(current, upper: false, width: w, height: h)
                        .overlay(Color.black.opacity(bottomAngle > 0 ? 0.22 : 0))
                        .rotation3DEffect(.degrees(bottomAngle), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.45)
                        .offset(y: h / 4).zIndex(3)
                }
            }
            .frame(width: w, height: h)
        }
        .onAppear { shown = value; old = value }
        .onChange(of: value) { _, next in change(to: next) }
        .onDisappear { task?.cancel() }
    }

    private func half(_ text: String, upper: Bool, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Image(uiImage: art).resizable().frame(width: width, height: height)
            glyph(text, width: width, height: height)
                .mask {
                    VStack(spacing: 0) {
                        Rectangle().frame(height: max(0, seam - gap / 2))
                        Color.clear.frame(height: gap)
                        Rectangle()
                    }
                    .frame(width: width, height: height)
                }
        }
        .frame(width: width, height: height)
        .offset(y: upper ? height / 4 : -height / 4)
        .frame(width: width, height: height / 2)
        .clipped()
    }

    @ViewBuilder private func glyph(_ text: String, width: CGFloat, height: CGFloat) -> some View {
        if text.hasPrefix("symbol:") {
            Image(systemName: String(text.dropFirst(7))).resizable().scaledToFit()
                .frame(width: width * 0.68, height: capHeight)
                .foregroundStyle(ink)
                .frame(width: width, height: height)
        } else {
            let base = UIFont(name: fontName, size: 100) ?? .systemFont(ofSize: 100, weight: .bold)
            let font = base.withSize(100 * capHeight / max(1, base.capHeight))
            Text(text)
                .font(Font(font as CTFont))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(ink)
                .scaleEffect(x: stretch, y: 1)
                .offset(y: font.lineHeight / 2 - (font.ascender - font.capHeight / 2) + seam - height / 2)
                .frame(width: width, height: height)
        }
    }

    private func change(to next: String) {
        task?.cancel()
        guard animated, !reduceMotion else {
            flipping = false
            shown = next
            return
        }
        old = shown ?? value
        shown = next
        topAngle = 0; bottomAngle = 90; flipping = true
        task = Task { @MainActor in
            withAnimation(.easeIn(duration: 0.22)) { topAngle = -90 }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            withAnimation(.interpolatingSpring(stiffness: 260, damping: 24)) { bottomAngle = 0 }
            try? await Task.sleep(for: .milliseconds(230))
            guard !Task.isCancelled else { return }
            flipping = false
        }
    }
}
