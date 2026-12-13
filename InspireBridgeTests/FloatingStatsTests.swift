import CoreMedia
import UIKit
import XCTest
@testable import InspireBridge

final class FloatingStatsTests: XCTestCase {
    func testTimeText() {
        func text(_ s: Int?) -> String {
            FloatingStats.Stats(watts: 0, cadence: 0, resistance: 0, rideSeconds: s).timeText
        }
        XCTAssertEqual(text(nil), "–")
        XCTAssertEqual(text(65), "1:05")
        XCTAssertEqual(text(3723), "1:02:03")
    }

    /// The frame must really contain drawn pixels, not a blank image.
    func testFrameIsNotBlank() throws {
        let stats = FloatingStats.Stats(watts: 147, cadence: 90, resistance: 20, rideSeconds: 3723)
        let sample = try XCTUnwrap(FloatingStats.makeSample(stats))
        let buffer = try XCTUnwrap(sample.imageBuffer)
        let image = CIImage(cvPixelBuffer: buffer)
        XCTAssertEqual(image.extent.size, FloatingStats.frameSize)

        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let count = CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer)
        let bytes = UnsafeRawBufferPointer(start: CVPixelBufferGetBaseAddress(buffer), count: count)
        // Alpha is always 255, so count bright colour bytes only (BGRA: byte 1 is green).
        let bright = stride(from: 1, to: count, by: 4).filter { bytes[$0] > 150 }.count
        XCTAssertGreaterThan(bright, 3000)

        let cg = try XCTUnwrap(CIContext().createCGImage(image, from: image.extent))
        let attachment = XCTAttachment(image: UIImage(cgImage: cg))
        attachment.name = "floating-stats"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
