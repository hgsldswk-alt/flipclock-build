import Foundation
import XCTest

final class ServerClockTests: XCTestCase {
    private func samples(offset: Double, rtt: Double, step: Double, count: Int, start: Double = 1_000.37) -> [ServerClockSample] {
        (0..<count).map { i in
            let sent = start + Double(i) * step
            let stamped = sent + rtt / 2 + offset
            return ServerClockSample(sent: sent, received: sent + rtt, serverSecond: stamped.rounded(.down))
        }
    }

    func testRecoversOffsetWithinReportedError() {
        for offset in [-1.234, 0.0, 0.42, 3.9] {
            let result = ServerClock.estimate(samples(offset: offset, rtt: 0.05, step: 0.11, count: 30))
            guard case .precise(let estimate, let error) = result else { return XCTFail("\(offset): \(result)") }
            XCTAssertLessThanOrEqual(abs(estimate - offset), error + 1e-9, "\(offset)")
            XCTAssertLessThan(error, 0.1)
        }
    }

    func testSlowNetworkGivesWiderButHonestError() {
        let result = ServerClock.estimate(samples(offset: 0.3, rtt: 0.4, step: 0.13, count: 30))
        guard case .precise(let estimate, let error) = result else { return XCTFail("\(result)") }
        XCTAssertLessThanOrEqual(abs(estimate - 0.3), error + 1e-9)
        XCTAssertGreaterThan(error, 0.05)
    }

    func testCachedDateHeaderIsUnreliable() {
        var s = samples(offset: 0, rtt: 0.05, step: 0.2, count: 20)
        s[10].serverSecond -= 100
        XCTAssertEqual(ServerClock.estimate(s), .unreliable)
    }

    func testNeedsMoreSamplesBeforeASecondBoundary() {
        XCTAssertEqual(ServerClock.estimate([]), .needMoreSamples)
        let one = samples(offset: 0, rtt: 0.05, step: 0.01, count: 3, start: 1_000.1)
        XCTAssertEqual(ServerClock.estimate(one), .needMoreSamples)
    }

    func testURLNormalisationAndHTTPDate() {
        XCTAssertEqual(ServerClock.url(from: " ticket.example.com/a ")?.absoluteString, "https://ticket.example.com/a")
        XCTAssertEqual(ServerClock.url(from: "http://x.org")?.scheme, "http")
        XCTAssertNil(ServerClock.url(from: "ftp://x.org"))
        XCTAssertNil(ServerClock.url(from: "localhost"))
        XCTAssertNil(ServerClock.url(from: "a b.com"))
        XCTAssertEqual(ServerClock.parseHTTPDate("Thu, 01 Jan 1970 00:01:05 GMT"), 65)
        XCTAssertNil(ServerClock.parseHTTPDate("yesterday"))
    }

    func testNextSendAimsJustBeforePredictedTick() {
        let send = ServerClock.nextSendTime(after: 100.2, current: .precise(offset: 0.5, error: 0.02), lastRoundTrip: 0.1)
        XCTAssertEqual(send, 100.44, accuracy: 1e-9)
        XCTAssertEqual(ServerClock.nextSendTime(after: 5, current: .unreliable, lastRoundTrip: 0.1), 5.12, accuracy: 1e-9)
    }
}
