import AVFoundation
import CoreAudio

/// Audio-only capture without an AVAudioEngine input/output graph.
final class MicrophoneCapture: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
  private static let queue = DispatchQueue(label: "org.opendevsociety.openskydive.microphone-input")
  private let session = AVCaptureSession()
  private let output = AVCaptureAudioDataOutput()
  private let receive: (CMSampleBuffer, [Float], Double) -> Void

  var running: Bool { session.isRunning }

  init(receive: @escaping (CMSampleBuffer, [Float], Double) -> Void) {
    self.receive = receive
  }

  func start() async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      Self.queue.async { [self] in
        do {
          guard let microphone = AVCaptureDevice.default(for: .audio) else {
            throw Problem("Choose an available microphone in Sound settings.")
          }
          let input = try AVCaptureDeviceInput(device: microphone)
          guard session.canAddInput(input), session.canAddOutput(output) else {
            throw Problem("Couldn’t configure microphone capture.")
          }
          session.beginConfiguration()
          session.addInput(input)
          session.addOutput(output)
          output.setSampleBufferDelegate(self, queue: Self.queue)
          session.commitConfiguration()
          session.startRunning()
          guard session.isRunning else { throw Problem("Couldn’t start microphone capture.") }
          continuation.resume()
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }

  func stop() {
    Self.queue.async { [self] in
      output.setSampleBufferDelegate(nil, queue: nil)
      session.stopRunning()
    }
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
    guard let description = sample.formatDescription, let stream = description.audioStreamBasicDescription,
      stream.mFormatID == kAudioFormatLinearPCM, sample.numSamples > 0,
      let buffer = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(cmAudioFormatDescription: description),
        frameCapacity: AVAudioFrameCount(sample.numSamples))
    else { return }
    buffer.frameLength = buffer.frameCapacity
    guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0,
      frameCount: Int32(buffer.frameLength), into: buffer.mutableAudioBufferList) == noErr
    else { return }
    let frames = Int(buffer.frameLength)
    let channelStride = buffer.stride
    let samples: [Float]
    if let channel = buffer.floatChannelData?[0] {
      samples = (0..<frames).map { channel[$0 * channelStride] }
    } else if let channel = buffer.int16ChannelData?[0] {
      samples = (0..<frames).map { Float(channel[$0 * channelStride]) / 32768 }
    } else if let channel = buffer.int32ChannelData?[0] {
      samples = (0..<frames).map { Float(channel[$0 * channelStride]) / 2147483648 }
    } else {
      return
    }
    receive(sample, samples, stream.mSampleRate)
  }

  static func route() -> String? {
    guard let microphone = AVCaptureDevice.default(for: .audio) else { return nil }
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var outputID = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
      &size, &outputID) == noErr, outputID != kAudioObjectUnknown else { return nil }
    address.mSelector = kAudioDevicePropertyDeviceUID
    var uid: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(outputID, &address, 0, nil, &size, &uid) == noErr,
      let uid else { return nil }
    return microphone.uniqueID + ":" + (uid.takeRetainedValue() as String)
  }
}
