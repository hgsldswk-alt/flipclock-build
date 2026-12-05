import Foundation
import XCTest

final class ReviewGateTests: XCTestCase {
    func testCoreReviewRequiresTwoActionsOnDifferentLocalDates() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let firstDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 23)))
        let nextDay = firstDay.addingTimeInterval(2 * 3600)
        let empty = try JSONDecoder().decode(CoreReviewProgress.self, from: Data("{}".utf8))
        XCTAssertFalse(empty.isEligible)
        let progress = CoreReviewProgress.recording(empty, at: firstDay, calendar: calendar)
        XCTAssertFalse(progress.isEligible)

        var sameDay = progress
        sameDay.record(at: firstDay, calendar: calendar)
        XCTAssertFalse(sameDay.isEligible)

        let data = try JSONEncoder().encode(progress)
        var twoDays = try JSONDecoder().decode(CoreReviewProgress.self, from: data)
        twoDays.record(at: nextDay, calendar: calendar)
        XCTAssertTrue(twoDays.isEligible)
    }

    func testReviewCanBeClaimedOnSecondDayAndOnlyOncePerVersion() throws {
        let calendar = Calendar(identifier: .gregorian)
        let firstDay = Date(timeIntervalSince1970: 0)
        let nextDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: firstDay))
        let version = String(1)
        let newVersion = String(2)
        var saved = AppData()
        var progress = CoreReviewProgress.recording(nil, at: firstDay, calendar: calendar)
        XCTAssertFalse(ReviewGate.claim(progress: progress, version: version, lastRequestedVersion: nil,
                                        reviewedVersions: &saved.reviewedVersions))
        var sameDay = progress
        sameDay.record(at: firstDay, calendar: calendar)
        XCTAssertFalse(ReviewGate.claim(progress: sameDay, version: version, lastRequestedVersion: nil,
                                        reviewedVersions: &saved.reviewedVersions))
        XCTAssertTrue(saved.reviewedVersions.isEmpty)

        progress.record(at: nextDay, calendar: calendar)
        XCTAssertTrue(ReviewGate.claim(progress: progress, version: version, lastRequestedVersion: nil,
                                       reviewedVersions: &saved.reviewedVersions))
        saved = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(saved))
        XCTAssertFalse(ReviewGate.claim(progress: progress, version: version, lastRequestedVersion: nil,
                                        reviewedVersions: &saved.reviewedVersions))
        XCTAssertTrue(ReviewGate.claim(progress: progress, version: newVersion, lastRequestedVersion: version,
                                       reviewedVersions: &saved.reviewedVersions))
        XCTAssertFalse(ReviewGate.claim(progress: progress, version: newVersion, lastRequestedVersion: nil,
                                        reviewedVersions: &saved.reviewedVersions))
        XCTAssertEqual(saved.reviewedVersions, [version, newVersion])

        saved = AppData()
        XCTAssertFalse(ReviewGate.claim(progress: progress, version: version, lastRequestedVersion: version,
                                        reviewedVersions: &saved.reviewedVersions))
        XCTAssertTrue(saved.reviewedVersions.isEmpty)
    }
}
