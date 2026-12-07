import Foundation

struct ServerClockSample: Equatable {
    var sent: TimeInterval
    var received: TimeInterval
    var serverSecond: TimeInterval
}

enum ServerClockEstimate: Equatable {
    case precise(offset: TimeInterval, error: TimeInterval)
    case unreliable
    case needMoreSamples
}

enum ServerClock {
    static let maxSamples = 40

    static func estimate(_ samples: [ServerClockSample]) -> ServerClockEstimate {
        let valid = samples.filter { $0.received >= $0.sent && $0.received - $0.sent < 10 }
        guard valid.count >= 2 else { return .needMoreSamples }
        var low = -Double.infinity
        var high = Double.infinity
        for s in valid {
            low = max(low, s.serverSecond - s.received)
            high = min(high, s.serverSecond + 1 - s.sent)
        }
        guard low < high else { return .unreliable }
        let error = (high - low) / 2
        guard error < 0.5 else { return .needMoreSamples }
        return .precise(offset: (low + high) / 2, error: error)
    }

    static func nextSendTime(after now: TimeInterval, current: ServerClockEstimate, lastRoundTrip: TimeInterval) -> TimeInterval {
        guard case .precise(let offset, _) = current else { return now + 0.12 }
        let serverNow = now + offset
        let nextTick = (serverNow + lastRoundTrip / 2).rounded(.down) + 1
        let send = nextTick - offset - lastRoundTrip / 2 - 0.01
        return send > now ? send : now + 0.12
    }

    static func url(from text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        if !t.lowercased().hasPrefix("http://") && !t.lowercased().hasPrefix("https://") { t = "https://" + t }
        guard let u = URL(string: t), let scheme = u.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = u.host, host.contains(".") else { return nil }
        return u
    }

    static func parseHTTPDate(_ value: String) -> TimeInterval? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: value)?.timeIntervalSince1970
    }
}
