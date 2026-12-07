import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest

final class ShareChimeAndWidgetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    func testShareCodeBothPrefixesWhitespaceAndCorruption() throws {
        var face = FaceConfiguration(); face.faceID = "olive"; face.foreground = "AB1234"; face.background = "000000"
        face.font = .condensed; face.format = .twelve; face.showSeconds = true; face.showDate = false
        for language in ["zh_CN", "en_US"] {
            let code = try XCTUnwrap(ShareCode.encode(face, locale: Locale(identifier: language)))
            XCTAssertTrue(code.hasPrefix(language == "zh_CN" ? "#翻页时钟#" : "#FlipClock#"))
            XCTAssertEqual(ShareCode.decode("before\n" + code + "\nafter"), face)
            let marker = language == "zh_CN" ? ShareCode.marker : ShareCode.englishMarker
            let wrapped = marker + code.dropFirst(marker.count).map(String.init).joined(separator: "\n")
            XCTAssertEqual(ShareCode.decode(wrapped), face)
        }
        XCTAssertNil(ShareCode.decode("#FlipClock#bad!#")); XCTAssertNil(ShareCode.decode(String(repeating: "x", count: 6001)))
        XCTAssertNil(ShareCode.decode("#FlipClock#a#")); XCTAssertNil(ShareCode.decode("nothing"))
        let packed = try XCTUnwrap(ShareCode.pack(Data("test".utf8)))
        XCTAssertEqual(ShareCode.unpack(packed), Data("test".utf8))
        var corrupt = packed; corrupt[corrupt.count - 1] ^= 1; XCTAssertNil(ShareCode.unpack(corrupt))
        face.foreground = "bad-hex"; XCTAssertNil(ShareCode.encode(face))
    }
    func testSharePhotoReadsLargeHEICAtBoundedSize() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".heic")
        defer { try? FileManager.default.removeItem(at: url) }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            throw XCTSkip("HEIC encoder unavailable on this runtime")
        }
        let context = try XCTUnwrap(CGContext(data: nil, width: 3200, height: 2400, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(gray: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 3200, height: 2400))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        guard CGImageDestinationFinalize(destination) else { throw XCTSkip("HEIC encoding unsupported on this runtime") }
        let photo = try await SharePhoto.thumbnail(at: url)
        XCTAssertEqual(photo.image.width, 2160)
        XCTAssertEqual(photo.image.height, 1620)
    }

    func testSharePhotoRejectsCorruptFileAndCancelledImport() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".heic")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("corrupt photo".utf8).write(to: url)
        do {
            _ = try await SharePhoto.thumbnail(at: url)
            XCTFail("Corrupt image decoded")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileReadCorruptFile)
        }

        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await SharePhoto.thumbnail(at: url)
        }
        do {
            _ = try await cancelled.value
            XCTFail("Cancelled image decoded")
        } catch is CancellationError {}
    }

    func testChimeFortyEightHourHorizonBudgetAndNightExclusion() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!
        let all = HourWindow(start: 0, end: 0)
        let dates = ChimeScheduler.dates(now: now, calendar: c, window: all, timerNotifications: 0)
        XCTAssertEqual(dates.count, 48); XCTAssertTrue(dates.allSatisfy { $0 > now && $0 <= now.addingTimeInterval(48 * 3600) })
        XCTAssertTrue(dates.allSatisfy { c.component(.minute, from: $0) == 0 && c.component(.second, from: $0) == 0 })
        XCTAssertEqual(ChimeScheduler.dates(now: now, calendar: c, window: all, timerNotifications: 1, existingOtherNotifications: 60).count, 3)
        XCTAssertTrue(ChimeScheduler.dates(now: now, window: all, timerNotifications: 1, existingOtherNotifications: 64).isEmpty)
        let daytime = ChimeScheduler.dates(now: now, calendar: c, window: HourWindow(start: 8, end: 22), night: HourWindow(start: 22, end: 7))
        XCTAssertTrue(daytime.allSatisfy { (8..<22).contains(c.component(.hour, from: $0)) })
        XCTAssertTrue(HourWindow(start: 22, end: 7).contains(0, endInclusive: false))
        XCTAssertFalse(HourWindow(start: 22, end: 7).contains(7, endInclusive: false))
    }
    func testWidgetEntriesConfigurationAndNightBoundary() {
        let entries = WidgetSnapshot.entryDates(now: now.addingTimeInterval(17.5))
        XCTAssertEqual(entries.count, 60); XCTAssertEqual(entries.first, now.addingTimeInterval(17.5))
        for index in 2..<entries.count { XCTAssertEqual(entries[index].timeIntervalSince(entries[index - 1]), 60) }
        var data = AppData(); data.face.faceID = "olive"; data.face.showSeconds = true; data.face.format = .twelve
        let snapshot = WidgetSnapshot(data: data, date: now)
        XCTAssertNil(snapshot.strings.second); XCTAssertNotNil(snapshot.strings.period)
        data.face.foreground = "FF0000"; data.face.font = .serif
        let free = WidgetSnapshot(data: data, date: now, freePeriod: false)
        XCTAssertFalse(free.premium); XCTAssertEqual(free.configuration.faceID, "ink")
        XCTAssertEqual(free.configuration.font, .mono); XCTAssertNil(free.configuration.foreground)
        XCTAssertEqual(WidgetSnapshot(data: data, date: now, freePeriod: true).configuration.faceID, "olive")
        data.entitlement.purchasedPro = true
        XCTAssertEqual(WidgetSnapshot(data: data, date: now, freePeriod: false).configuration.faceID, "olive")
        data.settings.nightMode = "auto"
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!
        let night = c.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 22))!
        XCTAssertTrue(data.settings.isNight(at: night, calendar: c))
        XCTAssertFalse(data.settings.isNight(at: night.addingTimeInterval(9 * 3600), calendar: c))
    }
    func testNixieWidgetFollowsSharedEntitlementAndNightMode() {
        var data = AppData()
        data.face.faceID = "nixie"
        XCTAssertFalse(Face.find(data.face.faceID).free)
        XCTAssertTrue(data.face.isValid)
        XCTAssertEqual(WidgetSnapshot(data: data, date: now, freePeriod: false).configuration.faceID, "ink")
        data.entitlement.purchasedPro = true
        XCTAssertEqual(WidgetSnapshot(data: data, date: now, freePeriod: false).configuration.faceID, "nixie")
        data.settings.nightMode = "manual"
        XCTAssertEqual(WidgetSnapshot(data: data, date: now, freePeriod: false).configuration.faceID, "night")
    }

    func testDefaultWidgetStyleAndIndependentAdvancedWidgetPreviews() {
        var data = AppData()
        data.face.faceID = "paper"
        data.settings.nightMode = "manual"
        let expiry = now.addingTimeInterval(WidgetSnapshot.previewDuration)
        data.widgetPreviewEnds[PremiumFeature.lockScreenWidget.rawValue] = expiry
        let free = WidgetSnapshot(data: data, date: now, freePeriod: false)
        XCTAssertEqual(free.configuration.faceID, "ink")
        XCTAssertTrue(free.allows(.lockScreenWidget))
        XCTAssertFalse(free.allows(.largerWidgets))
        XCTAssertFalse(free.allows(.transparentWidget))
        XCTAssertFalse(WidgetSnapshot(data: data, date: expiry, freePeriod: false).allows(.lockScreenWidget))
        data.entitlement.purchasedPro = true
        XCTAssertEqual(WidgetSnapshot(data: data, date: expiry, freePeriod: false).configuration.faceID, "night")
        XCTAssertTrue(WidgetSnapshot(data: data, date: expiry, freePeriod: false).allows(.largerWidgets))
    }
}
