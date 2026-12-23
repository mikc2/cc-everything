/// Maps a position in the audio given to the recogniser back to the time it was captured.
///
/// Counting samples is not enough: callbacks can stop, and silence can be added.
public struct AudioTimeline: Sendable {
  private struct Segment: Sendable {
    var position: Double
    var duration: Double
    var time: Double
  }

  private var segments: [Segment] = []
  /// Seconds of audio appended so far.
  public private(set) var length: Double = 0

  public init() {}

  /// The time of the first sample.
  public var origin: Double? { segments.first?.time }

  public mutating func append(duration: Double, capturedAt time: Double) {
    if let last = segments.last, abs(last.time + last.duration - time) < 0.005 {
      segments[segments.count - 1].duration += duration
    } else {
      segments.append(Segment(position: length, duration: duration, time: time))
    }
    length += duration
  }

  /// When audio starting at `position` was captured.
  public func startTime(at position: Double) -> Double? {
    time(at: position, segment: segments.last { $0.position <= position } ?? segments.first)
  }

  /// When audio ending at `position` was captured.
  public func endTime(at position: Double) -> Double? {
    time(at: position, segment: segments.last { $0.position < position } ?? segments.first)
  }

  private func time(at position: Double, segment: Segment?) -> Double? {
    guard let segment else { return nil }
    let offset = min(max(position - segment.position, 0), segment.duration)
    return segment.time + offset
  }
}
