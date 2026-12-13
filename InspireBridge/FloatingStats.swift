import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// Small stats window that floats over other apps (YouTube etc.).
/// iOS only allows this through Picture in Picture, so the stats are drawn as video
/// frames. Approach ported from qdomyos-zwift `src/ios/ios_floating_metrics.mm` (GPL-3.0).
@MainActor
final class FloatingStats: NSObject {
    struct Stats {
        var watts: Int
        var cadence: Int
        var resistance: Int
        var rideSeconds: Int?  // nil when no ride is running

        var timeText: String {
            guard let s = rideSeconds else { return "–" }
            return s >= 3600
                ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                : String(format: "%d:%02d", s / 60, s % 60)
        }
    }

    final class DisplayView: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    }

    nonisolated static let frameSize = CGSize(width: 480, height: 270)
    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    /// The preview inside the app. iOS lifts this view out into the floating window.
    let view = DisplayView()
    var onError: ((String) -> Void)?

    private var controller: AVPictureInPictureController?

    override init() {
        super.init()
        view.displayLayer.videoGravity = .resizeAspect
        NotificationCenter.default.addObserver(self, selector: #selector(appReturned),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    func setEnabled(_ enabled: Bool) {
        if enabled { enable() } else { disable() }
    }

    private func enable() {
        guard controller == nil, Self.isSupported else { return }
        do {
            // Picture in Picture needs a playback session. Mixing keeps YouTube's sound playing.
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, options: .mixWithOthers)
            try audio.setActive(true)
        } catch {
            onError?("Floating stats unavailable: \(error.localizedDescription)")
            return
        }
        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: view.displayLayer,
                                                                playbackDelegate: self)
        let pip = AVPictureInPictureController(contentSource: source)
        pip.delegate = self
        pip.requiresLinearPlayback = true  // no skip buttons
        pip.canStartPictureInPictureAutomaticallyFromInline = true
        controller = pip
    }

    private func disable() {
        guard let pip = controller else { return }
        pip.stopPictureInPicture()
        controller = nil
        view.displayLayer.sampleBufferRenderer.flush()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Opens the window without leaving the app first.
    func openNow() {
        guard let pip = controller, pip.isPictureInPicturePossible else {
            onError?("The floating window isn't ready yet. Try again in a moment.")
            return
        }
        pip.startPictureInPicture()
    }

    @objc private func appReturned() {
        controller?.stopPictureInPicture()
    }

    // MARK: Drawing

    /// Called once a second while enabled.
    func show(_ stats: Stats) {
        guard controller != nil, let sample = Self.makeSample(stats) else { return }
        let renderer = view.displayLayer.sampleBufferRenderer
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        if renderer.isReadyForMoreMediaData { renderer.enqueue(sample) }
    }

    nonisolated static func draw(_ stats: Stats, in context: CGContext) {
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        UIColor.black.setFill()
        UIRectFill(CGRect(origin: .zero, size: frameSize))

        let cells: [(String, String, UIColor)] = [
            ("WATT", "\(stats.watts)", .systemYellow),
            ("RPM", "\(stats.cadence)", .white),
            ("RESISTANCE", "\(stats.resistance)", .white),
            ("TIME", stats.timeText, .white),
        ]
        let cell = CGSize(width: frameSize.width / 2, height: frameSize.height / 2)
        for (i, (label, value, color)) in cells.enumerated() {
            let origin = CGPoint(x: CGFloat(i % 2) * cell.width, y: CGFloat(i / 2) * cell.height)
            drawCentered(label, font: .systemFont(ofSize: 22, weight: .semibold), color: .lightGray,
                         in: CGRect(x: origin.x, y: origin.y + 6, width: cell.width, height: 28))
            // "1:02:03" is wider than the other values, so it gets a smaller font.
            let size: CGFloat = value.count > 5 ? 54 : 80
            drawCentered(value, font: .monospacedDigitSystemFont(ofSize: size, weight: .bold), color: color,
                         in: CGRect(x: origin.x, y: origin.y + 34, width: cell.width, height: 96))
        }
    }

    private nonisolated static func drawCentered(_ text: String, font: UIFont, color: UIColor, in rect: CGRect) {
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let size = string.size()
        string.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    nonisolated static func makeSample(_ stats: Stats) -> CMSampleBuffer? {
        let width = Int(frameSize.width), height = Int(frameSize.height)
        let attributes = [
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
        ] as CFDictionary
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &buffer)
        guard let buffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return nil }
        // UIKit draws from the top left, Core Graphics from the bottom left.
        context.translateBy(x: 0, y: frameSize.height)
        context.scaleBy(x: 1, y: -1)
        draw(stats, in: context)

        guard let format = try? CMVideoFormatDescription(imageBuffer: buffer) else { return nil }
        let timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        guard let sample = try? CMSampleBuffer(imageBuffer: buffer, formatDescription: format, sampleTiming: timing)
        else { return nil }
        sample.sampleAttachments[0][.displayImmediately] = true
        return sample
    }
}

extension FloatingStats: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        let text = "Floating window couldn't open: \(error.localizedDescription)"
        Task { @MainActor in self.onError?(text) }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}

/// The stats are a live, never-ending "video", so playback controls do nothing.
extension FloatingStats: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                                completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

struct FloatingStatsPreview: UIViewRepresentable {
    let stats: FloatingStats
    func makeUIView(context: Context) -> FloatingStats.DisplayView { stats.view }
    func updateUIView(_ view: FloatingStats.DisplayView, context: Context) {}
}
