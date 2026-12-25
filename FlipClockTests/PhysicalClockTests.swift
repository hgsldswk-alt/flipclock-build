import XCTest

final class PhysicalClockTests: XCTestCase {
    func testDigitsFillFourCards() {
        XCTAssertEqual(PhysicalInfo.digits(hour: "10", minute: "24"), ["1", "0", "2", "4"])
        XCTAssertEqual(PhysicalInfo.digits(hour: "7", minute: "05"), ["", "7", "0", "5"])
    }

    func testCountdownCountsCalendarDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 23, minute: 50))!
        let exam = calendar.date(from: DateComponents(year: 2027, month: 1, day: 26, hour: 0, minute: 5))!
        XCTAssertEqual(PhysicalInfo.daysLeft(to: exam, from: now, calendar: calendar), 32)
        XCTAssertEqual(PhysicalInfo.daysLeft(to: now, from: now, calendar: calendar), 0)
        XCTAssertNil(PhysicalInfo.daysLeft(to: now.addingTimeInterval(-86400), from: now, calendar: calendar))
        XCTAssertNil(PhysicalInfo.daysLeft(to: nil, from: now, calendar: calendar))
        XCTAssertEqual(PhysicalInfo.countdown(title: "final exam", days: 32, unit: "days", today: "today"),
                       [.text("FINAL"), .text("EXAM"), .text("32"), .text("DAYS")])
        XCTAssertEqual(PhysicalInfo.countdown(title: "", days: 0, unit: "days", today: "today"), [.text("TODAY")])
    }

    func testCountdownSettingsSurviveOldSaves() throws {
        let old = try JSONDecoder().decode(ClockSettings.self, from: Data("{}".utf8))
        XCTAssertNil(old.countdownDate)
        XCTAssertEqual(old.countdownTitle, "")
        var settings = ClockSettings()
        settings.countdownTitle = "EXAM"
        settings.countdownDate = Date(timeIntervalSince1970: 1_800_000_000)
        let back = try JSONDecoder().decode(ClockSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(back.countdownTitle, "EXAM")
        XCTAssertEqual(back.countdownDate, settings.countdownDate)
    }

    func testEveryPhysicalFaceIsAPaidFace() {
        for face in ["board", "rain", "flight"] {
            guard let design = PhysicalDesign.of(face) else { return XCTFail(face) }
            XCTAssertEqual(design.cards.count, 4, face)
            XCTAssertNotNil(Face.all.first { $0.id == face && !$0.free }, face)
        }
        XCTAssertNil(PhysicalDesign.of("ink"))
    }
}
