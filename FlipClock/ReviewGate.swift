import Foundation

enum ReviewGate {
    static func canRequest(progress: CoreReviewProgress, version: String, lastRequestedVersion: String?,
                           reviewedVersions: [String]) -> Bool {
        progress.isEligible && lastRequestedVersion != version && !reviewedVersions.contains(version)
    }

    static func claim(progress: CoreReviewProgress, version: String, lastRequestedVersion: String?,
                      reviewedVersions: inout [String]) -> Bool {
        guard canRequest(progress: progress, version: version, lastRequestedVersion: lastRequestedVersion,
                         reviewedVersions: reviewedVersions) else { return false }
        reviewedVersions.append(version)
        return true
    }
}
