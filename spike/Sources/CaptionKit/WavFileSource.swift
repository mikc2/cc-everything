import Foundation
import MoonshineVoice

/// A PCM WAV file played out at real time, so lag measured on it means something.
public final class WavFileSource: AudioSource, @unchecked Sendable {
  private let audio: WAVData
  private let chunkSeconds: Double
  private let queue = DispatchQueue(label: "captions.wav", qos: .userInitiated)
  private let lock = NSLock()
  private var stopped = false

  /// The default chunk is the size the system tap delivers, so a file run behaves like a live one.
  public init(path: String, chunkSeconds: Double = 512.0 / 48_000) throws {
    audio = try loadWAVFile(path)
    self.chunkSeconds = chunkSeconds
  }

  public func start(
    onChunk: @escaping @Sendable (AudioChunk) -> Void,
    onFinish: @escaping @Sendable () -> Void
  ) throws {
    queue.async { [self] in
      let size = max(1, Int(Double(audio.sampleRate) * chunkSeconds))
      let begin = HostClock.now()
      var offset = 0
      while offset < audio.audioData.count, !isStopped {
        let end = min(offset + size, audio.audioData.count)
        // Absolute deadlines: a chunk exists once its last sample would have played.
        let due = begin + Double(end) / Double(audio.sampleRate)
        let wait = due - HostClock.now()
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        if isStopped { return }
        onChunk(
          AudioChunk(
            samples: Array(audio.audioData[offset..<end]),
            sampleRate: audio.sampleRate,
            time: begin + Double(offset) / Double(audio.sampleRate)))
        offset = end
      }
      if !isStopped { onFinish() }
    }
  }

  public func stop() {
    lock.withLock { stopped = true }
  }

  private var isStopped: Bool { lock.withLock { stopped } }
}
