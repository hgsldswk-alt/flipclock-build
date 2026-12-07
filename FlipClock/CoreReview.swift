import SwiftUI

@MainActor
final class CoreReview: ObservableObject {
    static let shared = CoreReview()
    private static let progressKey = "review.coreProgress"

    @Published private(set) var progress: CoreReviewProgress
    private let defaults: UserDefaults
    private let versionKey = "review.automaticVersion"
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    private let simulated = ProcessInfo.processInfo.arguments.contains(
        where: ["-demo", "-ui-testing", "-uitest", "-empty", "-ring", "-share", "-symbols", "-paid-mode", "-paywall", "-expired"].contains
    )

    private init() {
        let defaults = Store.defaults
        self.defaults = defaults
        let savedProgress = defaults.data(forKey: Self.progressKey)
            .flatMap { try? JSONDecoder().decode(CoreReviewProgress.self, from: $0) } ?? CoreReviewProgress()
        _progress = Published(initialValue: savedProgress)
    }

    func record(at date: Date = .now) {
        guard !simulated else { return }
        let updated = CoreReviewProgress.recording(progress, at: date)
        guard let data = try? JSONEncoder().encode(updated) else { return }
        defaults.set(data, forKey: Self.progressKey)
        progress = updated
    }

    func canRequest(reviewedVersions: [String]) -> Bool {
        !simulated && ReviewGate.canRequest(progress: progress, version: version,
                                            lastRequestedVersion: defaults.string(forKey: versionKey),
                                            reviewedVersions: reviewedVersions)
    }

    func attempt(for model: AppModel, _ request: () -> Void) {
        guard !simulated, UIApplication.shared.applicationState == .active,
              model.claimReview(progress: progress, version: version,
                                lastRequestedVersion: defaults.string(forKey: versionKey)) else { return }
        defaults.set(version, forKey: versionKey)
        request()
    }
}
