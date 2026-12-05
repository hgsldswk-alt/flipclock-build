import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct SharePhoto: Transferable {
    let image: CGImage

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try await thumbnail(at: received.file)
        }
    }

    static func thumbnail(at url: URL) async throws -> SharePhoto {
        try Task.checkCancellation()
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  CGImageSourceGetCount(source) > 0,
                  let image = CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2160
                  ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
            try Task.checkCancellation()
            return SharePhoto(image: image)
        }
        return try await withTaskCancellationHandler {
            let photo = try await worker.value
            try Task.checkCancellation()
            return photo
        } onCancel: {
            worker.cancel()
        }
    }
}
