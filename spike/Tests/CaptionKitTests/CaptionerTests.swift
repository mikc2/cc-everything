import Foundation
import MoonshineVoice
import Testing

@testable import CaptionKit

private final class Events: @unchecked Sendable {
  private let lock = NSLock()
  private var events: [(event: CaptionEvent, at: Double)] = []
  func add(_ event: CaptionEvent) { lock.withLock { events.append((event, HostClock.now())) } }
  var all: [(event: CaptionEvent, at: Double)] { lock.withLock { events } }
}

/// Speech made on the spot, so the repository holds no audio.
private func speech(_ text: String, rate: Int = 16_000) throws -> WAVData {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("captions-\(UUID().uuidString).wav")
  defer { try? FileManager.default.removeItem(at: url) }
  let say = Process()
  say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
  say.arguments = ["-v", "Samantha", "-o", url.path, "--data-format=LEI16@\(rate)", text]
  try say.run()
  say.waitUntilExit()
  return try loadWAVFile(url.path)
}

private let sentence = "The train to the city leaves at seven o'clock and arrives before noon."

/// Feeds the first `fraction` of the sentence at real time and then nothing, as a pause would.
private func pauseMidSentence(
  idleSilence: Bool, wait: Double
) async throws -> (events: Events, stopped: Double) {
  let audio = try speech(sentence)
  let events = Events()
  let captioner = try await Captioner.load(
    model: .tiny, idleSilence: idleSilence, onEvent: { events.add($0) })
  let samples = Array(audio.audioData.prefix(Int(Double(audio.audioData.count) * 0.6)))
  let begin = HostClock.now()
  for offset in stride(from: 0, to: samples.count, by: 1600) {
    let end = min(offset + 1600, samples.count)
    let due = begin + Double(end) / 16_000
    try await Task.sleep(for: .seconds(max(0, due - HostClock.now())))
    captioner.accept(
      AudioChunk(
        samples: Array(samples[offset..<end]), sampleRate: 16_000,
        time: begin + Double(offset) / 16_000))
  }
  let stopped = HostClock.now()
  try await Task.sleep(for: .seconds(wait))
  // Taken before `finish`, which would complete the line itself.
  let seen = Events()
  for entry in events.all { seen.add(entry.event) }
  captioner.finish()
  return (seen, stopped)
}

/// These download the tiny model on first use, so they only run when asked for.
@Suite(
  .serialized,
  .enabled(if: ProcessInfo.processInfo.environment["CAPTIONS_MODEL_TESTS"] != nil))
struct CaptionerTests {
  @Test func aPauseMidSentenceStillCompletesTheLine() async throws {
    let (events, _) = try await pauseMidSentence(idleSilence: true, wait: 6)
    let finals = events.all.map(\.event).filter(\.isFinal)
    #expect(finals.count == 1)
    #expect(finals.first?.text.lowercased().contains("train") == true)
    #expect(Set(finals.map(\.line)).count == finals.count)
  }

  @Test func withoutAddedSilenceTheLineStaysOpen() async throws {
    let (events, _) = try await pauseMidSentence(idleSilence: false, wait: 6)
    #expect(!events.all.isEmpty)
    #expect(events.all.allSatisfy { !$0.event.isFinal })
  }

  /// Chunks the size the tap delivers: the text must still refresh about twice a second.
  @Test func textRefreshesTwiceASecondWithTapSizedChunks() async throws {
    let audio = try speech(sentence, rate: 48_000)
    let events = Events()
    let captioner = try await Captioner.load(model: .tiny, onEvent: { events.add($0) })
    // What the tap delivers. Resampled, this is what can fall short of the engine's own gate.
    let size = 512
    let begin = HostClock.now()
    for offset in stride(from: 0, to: audio.audioData.count, by: size) {
      let end = min(offset + size, audio.audioData.count)
      try await Task.sleep(for: .seconds(max(0, begin + Double(end) / 48_000 - HostClock.now())))
      captioner.accept(
        AudioChunk(
          samples: Array(audio.audioData[offset..<end]), sampleRate: 48_000,
          time: begin + Double(offset) / 48_000))
    }
    captioner.finish()
    let partials = events.all.filter { !$0.event.isFinal }.map(\.at)
    let gaps = zip(partials.dropFirst(), partials).map { $0 - $1 }.sorted()
    try #require(!gaps.isEmpty)
    #expect(gaps[gaps.count / 2] < 0.75, "gaps: \(gaps)")
  }
}
