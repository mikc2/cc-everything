import Foundation
import Testing

@testable import CaptionKit
@testable import OpusKit

private func chunk(_ value: Float, at time: Double) -> AudioChunk {
  AudioChunk(samples: [Float](repeating: value, count: 1600), sampleRate: 16_000, time: time)
}

@Test func zeroBuffersAndNoCallbacksAreDifferentStates() {
  var monitor = SignalMonitor(startedAt: 0)
  #expect(monitor.state(now: 0.5) == .starting)
  #expect(monitor.state(now: 2) == .noCallbacks)
  for tick in 0..<30 { monitor.record(chunk(0, at: 0), now: Double(tick) / 10) }
  #expect(monitor.state(now: 2.9) == .zeros)
  monitor.record(chunk(0.5, at: 3), now: 3)
  #expect(monitor.state(now: 3) == .sound)
  #expect(monitor.state(now: 5) == .noCallbacks)
  #expect(monitor.chunks == 31)
  #expect(monitor.soundChunks == 1)
  #expect(monitor.takeWindowPeak() == 0.5)
  #expect(monitor.takeWindowPeak() == 0)
  #expect(monitor.peak == 0.5)
}

@Test func theFaintestSampleCountsAsSound() {
  var monitor = SignalMonitor(startedAt: 0)
  monitor.record(chunk(.leastNonzeroMagnitude, at: 0), now: 0.1)
  #expect(monitor.state(now: 0.1) == .sound)
}

@Test func timelineFollowsCaptureTimeAcrossAGap() throws {
  var timeline = AudioTimeline()
  #expect(timeline.startTime(at: 0) == nil)
  for index in 0..<10 { timeline.append(duration: 0.1, capturedAt: 100 + Double(index) / 10) }
  // Callbacks stop for five seconds.
  for index in 0..<10 { timeline.append(duration: 0.1, capturedAt: 106 + Double(index) / 10) }
  #expect(abs(timeline.length - 2) < 1e-9)
  #expect(timeline.origin == 100)
  #expect(abs(try #require(timeline.startTime(at: 0.5)) - 100.5) < 1e-9)
  #expect(abs(try #require(timeline.endTime(at: 1.5)) - 106.5) < 1e-9)
  // On the gap itself, an end belongs to what came before and a start to what comes after.
  let edge = 10 * 0.1
  #expect(abs(try #require(timeline.endTime(at: edge - 1e-9)) - 101) < 1e-6)
  #expect(abs(try #require(timeline.startTime(at: edge + 1e-9)) - 106) < 1e-6)
  #expect(abs(try #require(timeline.endTime(at: 99)) - 107) < 1e-9)
}

@Test func lagSummaryUsesNearestRank() throws {
  let summary = try #require(LagSummary([0.5, 0.1, 0.3, 0.2, 0.4]))
  #expect(summary.median == 0.3)
  #expect(summary.p90 == 0.5)
  #expect(summary.max == 0.5)
  #expect(LagSummary([]) == nil)
}

@Test func captionEventSurvivesJSON() throws {
  let event = CaptionEvent(line: 7, text: "Hello.", isFinal: true, start: 1, end: 2, lag: 0.25)
  let data = try JSONEncoder().encode(event)
  #expect(try JSONDecoder().decode(CaptionEvent.self, from: data) == event)
}

@Test func optionsAreParsed() throws {
  let options = try Options(["--file", "a.wav", "--model", "tiny", "--seconds", "3"])
  #expect(options.file == "a.wav")
  #expect(options.model == .tiny)
  #expect(options.seconds == 3)
  #expect(try Options([]).file == nil)
  for bad in [["--model", "huge"], ["--seconds", "0"], ["--file"], ["--loud", "1"]] {
    #expect(throws: Options.Problem.self) { try Options(bad) }
  }
}
