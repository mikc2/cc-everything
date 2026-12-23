/// Tells apart the two kinds of silence: buffers of exact zeros, and no callbacks at all.
public struct SignalMonitor: Sendable {
  public enum State: Sendable, Equatable {
    /// Too early to say.
    case starting
    case sound
    /// Buffers arrive and every sample is exactly zero.
    case zeros
    /// No buffers arrive.
    case noCallbacks
  }

  public private(set) var chunks = 0
  public private(set) var soundChunks = 0
  public private(set) var peak: Float = 0

  private var windowPeak: Float = 0
  private var lastChunk: Double
  private var lastSound: Double
  private let zeroAfter: Double
  private let stalledAfter: Double

  public init(startedAt: Double, zeroAfter: Double = 2, stalledAfter: Double = 1.5) {
    lastChunk = startedAt
    lastSound = startedAt
    self.zeroAfter = zeroAfter
    self.stalledAfter = stalledAfter
  }

  public mutating func record(_ chunk: AudioChunk, now: Double) {
    chunks += 1
    lastChunk = now
    let loudest = chunk.samples.reduce(0) { max($0, abs($1)) }
    if loudest > 0 {
      soundChunks += 1
      lastSound = now
      windowPeak = max(windowPeak, loudest)
      peak = max(peak, loudest)
    }
  }

  public func state(now: Double) -> State {
    if now - lastChunk >= stalledAfter { return .noCallbacks }
    if chunks > 0 && now - lastSound < zeroAfter && soundChunks > 0 { return .sound }
    if chunks > 0 && now - lastSound >= zeroAfter { return .zeros }
    return .starting
  }

  /// The loudest sample since the previous call.
  public mutating func takeWindowPeak() -> Float {
    defer { windowPeak = 0 }
    return windowPeak
  }
}
