import CryptoKit
import Foundation

enum WhisperDownload {
  private static let source = URL(
    string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin")!
  private static let bytes = 574_041_195
  private static let checksum = "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"

  static func install(at destination: URL) async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 45
    configuration.timeoutIntervalForResource = 900
    let session = URLSession(configuration: configuration)
    defer { session.invalidateAndCancel() }
    let (file, response) = try await session.download(from: source)
    defer { try? FileManager.default.removeItem(at: file) }
    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
      http.url?.scheme == "https"
    else { throw Problem("The Whisper download server returned an error.") }
    try place(file, at: destination)
  }

  static func verify(_ file: URL) throws {
    let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
    guard size == bytes else { throw Problem("The Whisper download was incomplete.") }
    let reader = try FileHandle(forReadingFrom: file)
    defer { try? reader.close() }
    var digest = SHA256()
    while let chunk = try reader.read(upToCount: 1024 * 1024), !chunk.isEmpty {
      try Task.checkCancellation()
      digest.update(data: chunk)
    }
    guard digest.finalize().map({ String(format: "%02x", $0) }).joined() == checksum else {
      throw Problem("The Whisper download failed its integrity check.")
    }
  }

  private static func place(_ file: URL, at destination: URL) throws {
    let manager = FileManager.default
    let folder = destination.deletingLastPathComponent()
    try manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let staged = folder.appendingPathComponent(".whisper-\(UUID()).download")
    defer { try? manager.removeItem(at: staged) }
    try manager.moveItem(at: file, to: staged)
    try verify(staged)
    try Task.checkCancellation()
    do {
      try manager.moveItem(at: staged, to: destination)
    } catch {
      // Another installer may have completed the same download.
      guard manager.fileExists(atPath: destination.path) else { throw error }
      try verify(destination)
    }
  }
}
