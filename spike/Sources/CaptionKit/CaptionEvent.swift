/// One state of one caption line. Later events for the same line replace earlier ones.
public struct CaptionEvent: Codable, Sendable, Equatable {
  public var line: UInt64
  public var text: String
  public var isFinal: Bool
  /// Seconds of real time from the first captured audio to the start of the line.
  public var start: Double
  /// The same, to the end of the audio this text covers.
  public var end: Double
  /// Seconds from the capture of the audio at `end` to this event.
  public var lag: Double

  public init(
    line: UInt64, text: String, isFinal: Bool, start: Double, end: Double, lag: Double
  ) {
    self.line = line
    self.text = text
    self.isFinal = isFinal
    self.start = start
    self.end = end
    self.lag = lag
  }
}

/// Median, 90th percentile and worst of a set of delays.
public struct LagSummary: Sendable, Equatable {
  public var count: Int
  public var median: Double
  public var p90: Double
  public var max: Double

  public init?(_ values: [Double]) {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    // Nearest rank.
    func rank(_ fraction: Double) -> Double {
      sorted[Swift.max(0, Int((fraction * Double(sorted.count)).rounded(.up)) - 1)]
    }
    count = sorted.count
    median = rank(0.5)
    p90 = rank(0.9)
    max = sorted[sorted.count - 1]
  }
}
