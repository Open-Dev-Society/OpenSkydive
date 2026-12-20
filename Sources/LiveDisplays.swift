import AppKit
import ScreenCaptureKit

struct DisplayObservation {
  struct Tile {
    let display: CGDirectDisplayID
    let pixels: CGRect
    let screen: CGRect

    func position(_ pixel: CGPoint, in rect: CGRect) -> CGPoint {
      CGPoint(x: rect.minX + (pixel.x - pixels.minX) * rect.width / pixels.width,
        y: rect.minY + (pixel.y - pixels.minY) * rect.height / pixels.height)
    }
  }

  let id: UUID
  let image: CGImage
  let tiles: [Tile]

  var snapshot: Attachment { Attachment(image: image, name: "Live displays", lines: []) }

  var layout: String {
    tiles.enumerated().map { index, tile in
      let r = tile.pixels
      return "Display \(index + 1) image bounds: \(Int(r.minX)),\(Int(r.minY)) to \(Int(r.maxX)),\(Int(r.maxY))"
    }.joined(separator: "\n")
  }

  func screenPoint(_ pixel: CGPoint) -> CGPoint? {
    guard let tile = tiles.first(where: { $0.pixels.contains(pixel) }) else { return nil }
    return tile.position(pixel, in: tile.screen)
  }

  static func compose(_ screens: [(CGDirectDisplayID, CGRect, CGImage)], id: UUID) -> DisplayObservation? {
    if screens.count == 1, let (display, bounds, image) = screens.first {
      let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
      return DisplayObservation(id: id, image: image, tiles: [Tile(display: display, pixels: rect, screen: bounds)])
    }
    guard !screens.isEmpty else { return nil }
    let columns = Int(ceil(sqrt(Double(screens.count))))
    let rows = (screens.count + columns - 1) / columns
    let cellWidth = min(1200, 2400 / columns)
    let cellHeight = min(800, 1600 / rows)
    let width = columns * cellWidth
    let height = rows * cellHeight
    guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    canvas.setFillColor(CGColor(gray: 0.12, alpha: 1))
    canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
    var tiles = [Tile]()
    for (index, (display, bounds, frame)) in screens.enumerated() {
      let scale = min(Double(cellWidth - 8) / Double(frame.width), Double(cellHeight - 8) / Double(frame.height))
      let w = max(1, Int(Double(frame.width) * scale))
      let h = max(1, Int(Double(frame.height) * scale))
      let x = index % columns * cellWidth + (cellWidth - w) / 2
      let y = index / columns * cellHeight + (cellHeight - h) / 2
      canvas.draw(frame, in: CGRect(x: x, y: height - y - h, width: w, height: h))
      tiles.append(Tile(display: display, pixels: CGRect(x: x, y: y, width: w, height: h), screen: bounds))
    }
    return canvas.makeImage().map { DisplayObservation(id: id, image: $0, tiles: tiles) }
  }
}

/// A ScreenCaptureKit stream per display, with one current frame retained per stream.
@MainActor final class LiveDisplays {
  private struct Display {
    let id: CGDirectDisplayID
    let bounds: CGRect
    let stream: SCStream
    let output: LiveWindowCapture
  }

  private var id = UUID()
  private var displays = [Display]()
  var running: Bool { !displays.isEmpty }
  private(set) var usesPicker = false
  var layoutIsCurrent: Bool { displays.allSatisfy { CGDisplayBounds($0.id) == $0.bounds } }

  func start(selected: SCContentFilter? = nil, onStop: @escaping () -> Void) async throws -> Int {
    try Task.checkCancellation()
    guard selected != nil || CGPreflightScreenCaptureAccess() else {
      throw Problem("Allow Screen Recording to share all displays live.")
    }
    stop()
    let active = id
    let sources: [(SCDisplay, SCContentFilter)]
    if let selected {
      guard selected.includedDisplays.count == 1, let display = selected.includedDisplays.first else {
        throw Problem("Select one entire display in the macOS picker.")
      }
      sources = [(display, selected)]
      usesPicker = true
    } else {
      let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
      let excluded = content.applications.filter { $0.processID == getpid() }
      sources = content.displays.sorted { lhs, rhs in
        if lhs.displayID == CGMainDisplayID() { return rhs.displayID != CGMainDisplayID() }
        if rhs.displayID == CGMainDisplayID() { return false }
        return lhs.displayID < rhs.displayID
      }.map { display in
        (display, SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: []))
      }
    }
    try Task.checkCancellation()
    guard active == id else { throw CancellationError() }
    guard !sources.isEmpty else { throw Problem("macOS reported no displays to share.") }
    do {
      for (screen, filter) in sources {
        let config = SCStreamConfiguration()
        let scale = min(1, 1536.0 / Double(max(1, screen.width, screen.height)))
        config.width = max(2, Int(Double(screen.width) * scale))
        config.height = max(2, Int(Double(screen.height) * scale))
        config.minimumFrameInterval = CMTime(value: 1, timescale: 8)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        let output = LiveWindowCapture { [weak self] in
          Task { @MainActor in
            guard let self, self.id == active else { return }
            self.stop()
            onStop()
          }
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        displays.append(Display(id: screen.displayID, bounds: CGDisplayBounds(screen.displayID),
          stream: stream, output: output))
        try await stream.startCapture()
        try Task.checkCancellation()
        guard active == id else {
          try? await stream.stopCapture()
          throw CancellationError()
        }
      }
      return displays.count
    } catch {
      if active == id { stop() }
      throw error
    }
  }

  func stop() {
    id = UUID()
    usesPicker = false
    let previous = displays
    displays.removeAll()
    for display in previous { Task { try? await display.stream.stopCapture() } }
  }

  func stillSharing(_ active: UUID) -> Bool { running && active == id }

  func observation() -> DisplayObservation? {
    let frames = displays.compactMap { display -> (CGDirectDisplayID, CGRect, CGImage)? in
      guard CGDisplayBounds(display.id) == display.bounds, let image = display.output.image() else { return nil }
      return (display.id, display.bounds, image)
    }
    guard frames.count == displays.count else { return nil }
    return DisplayObservation.compose(frames, id: id)
  }

  func pointIsCurrent(_ pixel: CGPoint, in observation: DisplayObservation) -> Bool {
    guard stillSharing(observation.id), let tile = observation.tiles.first(where: { $0.pixels.contains(pixel) }),
      let capture = displays.first(where: { $0.id == tile.display }),
      CGDisplayBounds(tile.display) == tile.screen, let current = capture.output.image()
    else { return false }
    let size = CGRect(x: 0, y: 0, width: current.width, height: current.height)
    let point = tile.position(pixel, in: size)
    let patch = CGRect(x: pixel.x - 12, y: pixel.y - 12, width: 24, height: 24).intersection(tile.pixels)
    let currentPatch = CGRect(x: point.x + (patch.minX - pixel.x) * size.width / tile.pixels.width,
      y: point.y + (patch.minY - pixel.y) * size.height / tile.pixels.height,
      width: patch.width * size.width / tile.pixels.width, height: patch.height * size.height / tile.pixels.height)
    guard let before = Self.sample(observation.image, crop: patch),
      let now = Self.sample(current, crop: currentPatch) else { return false }
    let error = zip(before, now).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
    return error < before.count * 12
  }

  private static func sample(_ image: CGImage, crop: CGRect) -> [UInt8]? {
    guard let patch = image.cropping(to: crop.integral),
      let canvas = CGContext(data: nil, width: 12, height: 12, bitsPerComponent: 8,
        bytesPerRow: 12, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
      let buffer = canvas.data else { return nil }
    canvas.draw(patch, in: CGRect(x: 0, y: 0, width: 12, height: 12))
    return Array(UnsafeBufferPointer(start: buffer.assumingMemoryBound(to: UInt8.self), count: 144))
  }
}

extension Session {
  var liveShareName: String? {
    if liveDisplayCount > 0 {
      return liveDisplayCount == 1 ? "Entire display" : "All \(liveDisplayCount) displays"
    }
    return liveWindowName
  }

  func shareAllDisplays() {
    guard displayShareTask == nil, liveDisplayCount == 0 || liveDisplays.usesPicker else { return }
    guard CGPreflightScreenCaptureAccess() else {
      wantsDisplayAccess = true
      screenSetup = true
      accessNeeded = false
      showVoice()
      _ = CGRequestScreenCaptureAccess()
      refreshPermissions()
      return
    }
    stopAllDisplays()
    wantsDisplayAccess = false
    screenSetup = false
    picker.stopLive()
    startDisplayCapture()
  }

  func shareEntireDisplay() {
    wantsDisplayAccess = false
    screenSetup = false
    picker.choose(self, live: true, display: true)
  }

  func startDisplayCapture(selected: SCContentFilter? = nil) {
    displayShareTask = Task { [weak self] in
      guard let self else { return }
      defer { if !Task.isCancelled { self.displayShareTask = nil } }
      do {
        let count = try await self.liveDisplays.start(selected: selected) { [weak self] in
          guard let self, self.liveDisplayCount > 0 else { return }
          self.stopAllDisplays()
          self.present(.error, "Live display sharing ended. You can start it again from Workspace.")
        }
        try Task.checkCancellation()
        self.liveDisplayCount = count
        self.showVoice()
      } catch is CancellationError {
        return
      } catch {
        self.present(.error, "Couldn’t start live display sharing. " + error.localizedDescription)
      }
    }
  }

  func stopAllDisplays(keepPicker: Bool = false) {
    displayShareTask?.cancel()
    displayShareTask = nil
    if wantsDisplayAccess { screenSetup = false }
    wantsDisplayAccess = false
    liveDisplays.stop()
    liveDisplayCount = 0
    if !keepPicker { picker.finishIfIdle() }
  }

  func stopSharing() {
    stopAllDisplays()
    picker.stopLive()
  }

  func latestDisplayView() async throws -> DisplayObservation? {
    for _ in 0..<8 {
      try checkForDirectionChange()
      guard liveDisplayCount > 0 else { return nil }
      if let view = liveDisplays.observation() { return view }
      try await Task.sleep(for: .milliseconds(80))
    }
    throw Problem("A live display hasn’t provided an image yet. Wait a moment or restart sharing from Workspace.")
  }
}
