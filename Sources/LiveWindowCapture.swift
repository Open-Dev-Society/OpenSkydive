import CoreImage
import ScreenCaptureKit

/// Keeps only the latest complete frame. The stream callback never runs OCR.
final class LiveWindowCapture: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
  private let lock = NSLock()
  private var frame: CVPixelBuffer?
  private let renderer = CIContext(options: [.cacheIntermediates: false])
  private let stopped: @Sendable () -> Void
  let queue = DispatchQueue(label: "org.opendevsociety.openskydive.shared-window")

  init(stopped: @escaping @Sendable () -> Void) { self.stopped = stopped }

  func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, sample.isValid,
      let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]],
      let raw = attachments.first?[.status] as? Int, let status = SCFrameStatus(rawValue: raw)
    else { return }
    switch status {
    case .complete: lock.withLock { frame = sample.imageBuffer }
    case .blank, .suspended, .stopped: lock.withLock { frame = nil }
    default: break
    }
  }

  func image() -> CGImage? {
    guard let frame = lock.withLock({ frame }) else { return nil }
    let image = CIImage(cvPixelBuffer: frame)
    return renderer.createCGImage(image, from: image.extent)
  }

  func stream(_ stream: SCStream, didStopWithError error: Error) { stopped() }
}
