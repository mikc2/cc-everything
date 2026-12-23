/// Says once whether anything can be heard. A tap without permission delivers exact zeros, but so
/// does a paused video, so silence is only reported if there has never been sound.
public struct HearingWatch: Sendable {
  private var monitor: SignalMonitor
  private var reported: HelperMessage.Audio?
  private let startedAt: Double
  private let patience: Double

  public init(startedAt: Double, patience: Double = 5) {
    monitor = SignalMonitor(startedAt: startedAt)
    self.startedAt = startedAt
    self.patience = patience
  }

  public mutating func record(_ chunk: AudioChunk, now: Double) {
    monitor.record(chunk, now: now)
  }

  /// What is newly worth saying, if anything.
  public mutating func news(now: Double) -> HelperMessage.Audio? {
    let state: HelperMessage.Audio? =
      monitor.soundChunks > 0 ? .sound : now - startedAt >= patience ? .silent : nil
    guard let state, state != reported else { return nil }
    reported = state
    return state
  }
}
