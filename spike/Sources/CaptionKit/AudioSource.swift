import Dispatch

/// Mono audio, stamped with the time its first sample was captured.
public struct AudioChunk: Sendable {
  public var samples: [Float]
  public var sampleRate: Int
  /// Seconds on the ``HostClock``.
  public var time: Double

  public init(samples: [Float], sampleRate: Int, time: Double) {
    self.samples = samples
    self.sampleRate = sampleRate
    self.time = time
  }

  public var duration: Double { Double(samples.count) / Double(sampleRate) }
}

/// Monotonic time since boot, the same base as Core Audio host time. It stops while the Mac sleeps.
public enum HostClock {
  public static func now() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
  }
}

/// Where audio comes from. A source may go quiet without finishing: callbacks can simply stop.
public protocol AudioSource: AnyObject {
  /// Starts delivering chunks, one at a time and in order, off the audio thread.
  /// `onFinish` is called if the source runs out by itself.
  func start(
    onChunk: @escaping @Sendable (AudioChunk) -> Void,
    onFinish: @escaping @Sendable () -> Void
  ) throws

  /// Stops delivery and releases everything. Safe to call twice.
  func stop()
}
