import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import os
import SwiftUI
import UIKit

@MainActor
final class FloatingClock: NSObject, ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var possible = false
    @Published private(set) var failed = false
    let surface = FloatingClockSurface()
    private var controller: AVPictureInPictureController?
    private var observation: NSKeyValueObservation?
    private var update: Task<Void, Never>?
    private var textAt: ((Date) -> String)?
    private nonisolated let playbackPaused = OSAllocatedUnfairLock(initialState: false)

    var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func prepare(_ textAt: @escaping (Date) -> String) {
        guard supported else { return }
        self.textAt = textAt
        if controller == nil {
            let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: surface.videoLayer,
                                                                    playbackDelegate: self)
            let pip = AVPictureInPictureController(contentSource: source)
            pip.requiresLinearPlayback = true
            pip.delegate = self
            controller = pip
            observation = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.possible = self?.controller?.isPictureInPicturePossible == true }
            }
        }
        draw()
        guard update == nil else { return }
        update = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let duration = ClockFormat.nextSecond(after: Date()).timeIntervalSinceNow
                do { try await Task.sleep(for: .seconds(max(0.01, duration))) } catch { return }
                self?.draw()
            }
        }
    }

    func toggle() {
        if active {
            controller?.stopPictureInPicture()
        } else if possible {
            failed = false
            let session = AVAudioSession.sharedInstance()
            do { try session.setCategory(.playback, options: [.mixWithOthers]) }
            catch { failed = true; return }
            playbackPaused.withLock { $0 = false }
            draw()
            controller?.startPictureInPicture()
        }
    }

    func releasePreview() {
        guard !active else { return }
        update?.cancel()
        update = nil
        textAt = nil
    }

    private func draw() {
        guard !playbackPaused.withLock({ $0 }), let value = textAt?(Date()) else { return }
        surface.render(value)
    }
}

extension FloatingClock: AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in active = true }
    }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            active = false
            playbackPaused.withLock { $0 = false }
            if surface.window == nil { releasePreview() }
        }
    }
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in active = false; failed = true }
    }
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        playbackPaused.withLock { $0 = !playing }
        Task { @MainActor in
            draw()
            controller?.invalidatePlaybackState()
        }
    }
    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }
    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        playbackPaused.withLock { $0 }
    }
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

@MainActor
final class FloatingClockSurface: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var videoLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    private let size = CGSize(width: 512, height: 216)

    func render(_ text: String) {
        if videoLayer.status == .failed { videoLayer.flush() }
        guard videoLayer.isReadyForMoreMediaData else { return }
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.075, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: text.count > 9 ? 59 : 82, weight: .semibold),
                .foregroundColor: UIColor(white: 0.94, alpha: 1), .paragraphStyle: paragraph
            ]
            let height = (text as NSString).size(withAttributes: attributes).height
            (text as NSString).draw(in: CGRect(x: 10, y: (size.height - height) / 2, width: size.width - 20, height: height),
                                    withAttributes: attributes)
        }
        var buffer: CVPixelBuffer?
        let properties: [String: Any] = [kCVPixelBufferCGImageCompatibilityKey as String: true,
                                         kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                                         kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        guard CVPixelBufferCreate(kCFAllocatorDefault, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                                  properties as CFDictionary, &buffer) == kCVReturnSuccess,
              let buffer, let cgImage = image.cgImage else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height),
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        context?.draw(cgImage, in: CGRect(origin: .zero, size: size))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        var description: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                                                           formatDescriptionOut: &description) == noErr, let description else { return }
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer,
                                                       formatDescription: description, sampleTiming: &timing,
                                                       sampleBufferOut: &sample) == noErr, let sample else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        videoLayer.enqueue(sample)
    }
}

struct FloatingClockControls: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: FloatingClock
    @State private var stopwatch = false

    var body: some View {
        if clock.supported && !model.isolated {
            Section(L.t("悬浮时钟")) {
                Picker(L.t("悬浮时钟"), selection: $stopwatch) {
                    Text(L.t("时钟")).tag(false)
                    Text(L.t("秒表")).tag(true)
                }.pickerStyle(.segmented).disabled(clock.active)
                FloatingClockPreview(surface: clock.surface)
                    .frame(height: 100)
                    .accessibilityHidden(true)
                if stopwatch {
                    Button(model.data.stopwatch.isRunning ? L.t("暂停") : L.t("开始")) {
                        let date = Date()
                        if model.data.stopwatch.isRunning { model.data.stopwatch.pause(now: date) }
                        else { model.data.stopwatch.start(now: date) }
                        model.persist()
                    }
                }
                Button(clock.active ? L.t("停止") : L.t("开启悬浮"), action: clock.toggle)
                    .disabled(!clock.active && !clock.possible)
                if clock.failed { Text(L.t("暂时无法开启悬浮窗口。")).foregroundStyle(.secondary) }
            }
            .onAppear { prepare() }
            .onChange(of: stopwatch) { _, _ in prepare() }
            .onDisappear { clock.releasePreview() }
        }
    }

    private func prepare() {
        let showsStopwatch = stopwatch
        clock.prepare { [weak model] date in
            guard let model else { return "" }
            if showsStopwatch { return ClockFormat.timerCards(Int(model.data.stopwatch.elapsed(now: date))).joined(separator: ":") }
            return ClockFormat.strings(at: date, settings: model.configuration).time
        }
    }
}

private struct FloatingClockPreview: UIViewRepresentable {
    let surface: FloatingClockSurface

    func makeUIView(context: Context) -> FloatingClockSurface {
        surface.videoLayer.videoGravity = .resizeAspect
        return surface
    }

    func updateUIView(_ uiView: FloatingClockSurface, context: Context) {}
}
