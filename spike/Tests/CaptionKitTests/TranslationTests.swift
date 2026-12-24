import Foundation
import Testing

@testable import CaptionKit
@testable import OpusKit

private func final(_ line: UInt64, _ text: String) -> CaptionEvent {
  CaptionEvent(line: line, text: text, isFinal: true, start: 0, end: 1, lag: 0)
}

private final class Results: @unchecked Sendable {
  private let lock = NSLock()
  private var lines: [TranslatedLine] = []
  func add(_ line: TranslatedLine) { lock.withLock { lines.append(line) } }
  var all: [TranslatedLine] { lock.withLock { lines } }
  var numbers: [UInt64] { all.map(\.source.line) }
  var texts: [String?] { all.map { try? $0.result.get() } }
}

private struct Refused: LocalizedError {
  var errorDescription: String? { "refused" }
}

/// Text says what to do: a number of milliseconds to take, "throw", "empty" or "never".
private final class FakeTranslator: Translator, @unchecked Sendable {
  private let lock = NSLock()
  private var seen: [String] = []
  private var closes = 0
  private var busy = 0
  private var most = 0
  var asked: [String] { lock.withLock { seen } }
  var closeCount: Int { lock.withLock { closes } }
  var mostAtOnce: Int { lock.withLock { most } }

  func translate(_ english: String) async throws -> String {
    lock.withLock {
      seen.append(english)
      busy += 1
      most = max(most, busy)
    }
    defer { lock.withLock { busy -= 1 } }
    switch english {
    case "throw": throw Refused()
    case "empty": return ""
    case "never": try await Task.sleep(for: .seconds(30))
    default: try await Task.sleep(for: .milliseconds(Int(english) ?? 0))
    }
    return "zh:\(english)\nmore"
  }

  func close() { lock.withLock { closes += 1 } }
}

struct TranslationQueueTests {
  @Test func linesComeBackInOrderOneAtATimeAndSubmitDoesNotWait() async {
    let translator = FakeTranslator()
    let results = Results()
    let queue = TranslationQueue(translator) { results.add($0) }
    let started = HostClock.now()
    for (index, text) in ["120", "10", "60", "0"].enumerated() {
      queue.submit(final(UInt64(index), text))
    }
    #expect(HostClock.now() - started < 0.1)
    await queue.finish()
    #expect(results.numbers == [0, 1, 2, 3])
    #expect(results.texts.first == "zh:120 more")
    #expect(translator.mostAtOnce == 1)
    // The delay counts the wait for the lines ahead; the translator's own time does not.
    #expect(results.all[1].delay > results.all[1].took + 0.08)
  }

  @Test func onlyFinalLinesAreTranslated() async {
    let translator = FakeTranslator()
    let results = Results()
    let queue = TranslationQueue(translator) { results.add($0) }
    var partial = final(0, "0")
    partial.isFinal = false
    queue.submit(partial)
    queue.submit(final(0, "1"))
    await queue.finish()
    #expect(translator.asked == ["1"])
    #expect(results.numbers == [0])
  }

  @Test func everyFinalLineGetsATranslationOrAProblem() async {
    let results = Results()
    let queue = TranslationQueue(FakeTranslator()) { results.add($0) }
    for (index, text) in ["throw", "1", "empty", ""].enumerated() {
      queue.submit(final(UInt64(index), text))
    }
    await queue.finish()
    queue.submit(final(4, "1"))
    #expect(results.numbers == [0, 1, 2, 3, 4])
    #expect(results.texts == [nil, "zh:1 more", nil, "", nil])
    #expect(results.all[0].result == .failure(.unavailable("refused")))
  }

  @Test func aTranslatorThatStopsAnsweringIsClosedAndLaterLinesFailAtOnce() async {
    let translator = FakeTranslator()
    let results = Results()
    let queue = TranslationQueue(translator, timeout: 0.2) { results.add($0) }
    let started = HostClock.now()
    for (index, text) in ["never", "1", "1"].enumerated() {
      queue.submit(final(UInt64(index), text))
    }
    await queue.finish()
    #expect(HostClock.now() - started < 5)
    #expect(results.texts == [nil, nil, nil])
    #expect(results.all[0].result == .failure(.timedOut(0.2)))
    #expect(translator.asked == ["never"])
    #expect(translator.closeCount == 1)
  }
}

/// The helper process, with stub_helper.py in place of the model.
@Suite(.serialized) struct OpusTranslatorTests {
  private func command(_ mode: String) -> OpusTranslator.Command {
    let stub = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "translator/stub_helper.py")
    return .init(
      executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-I", stub.path, mode])
  }

  private func alive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }

  @Test func oneHelperAnswersEveryLineUntilClosed() async throws {
    let translator = try await OpusTranslator.load(command("ok"))
    let pid = translator.processID
    #expect(try await translator.translate("one \"two\"\nthree") == "zh:one \"two\"\nthree")
    #expect(try await translator.translate("燈塔") == "zh:燈塔")
    #expect(translator.processID == pid)
    #expect(alive(pid))
    translator.close()
    translator.close()
    #expect(!alive(pid))
    await #expect(throws: TranslationProblem.self) { try await translator.translate("late") }
  }

  @Test func droppingTheTranslatorStopsTheHelper() async throws {
    var translator: OpusTranslator? = try await OpusTranslator.load(command("ok"))
    let pid = try #require(translator?.processID)
    translator = nil
    #expect(!alive(pid))
  }

  private final class Held: @unchecked Sendable { var translator: OpusTranslator? }

  /// In a task of its own, where the hang happens, so that it fails the test and not the run.
  private func finishes(_ work: @escaping @Sendable () -> Void) -> Bool {
    let done = DispatchSemaphore(value: 0)
    Task.detached {
      work()
      done.signal()
    }
    return done.wait(timeout: .now() + 10) == .success
  }

  /// `close` has blocked for ever after the helper had already exited. It happens by chance, so
  /// this asks many times: passing makes the hang unlikely, not impossible.
  @Test func closingNeverBlocks() async throws {
    for round in 0..<300 {
      let held = Held()
      held.translator = try await OpusTranslator.load(command("ok"))
      let pid = try #require(held.translator?.processID)
      let explicit = round.isMultiple(of: 2)
      let returned = finishes {
        if explicit { held.translator?.close() }
        held.translator = nil  // Otherwise `deinit` does the closing.
      }
      try #require(returned, "hung in round \(round), \(explicit ? "close" : "deinit")")
      #expect(!alive(pid))
    }
  }

  @Test func aHelperThatDiesFailsTheLinesAfterIt() async throws {
    let translator = try await OpusTranslator.load(command("die:1"))
    defer { translator.close() }
    let results = Results()
    let queue = TranslationQueue(translator) { results.add($0) }
    for index in 0..<3 { queue.submit(final(UInt64(index), "line \(index)")) }
    await queue.finish()
    #expect(results.texts == ["zh:line 0", nil, nil])
    #expect(results.all[2].result == .failure(.unavailable("the Opus-MT helper has stopped")))
  }

  @Test func aHelperThatDoesNotStartIsAnError() async {
    await #expect(throws: TranslationProblem.self) {
      try await OpusTranslator.load(command("no-start"))
    }
  }

  @Test(arguments: ["hang", "stubborn"])
  func aHungHelperIsStopped(mode: String) async throws {
    let translator = try await OpusTranslator.load(command(mode))
    let pid = translator.processID
    let results = Results()
    let queue = TranslationQueue(translator, timeout: 0.3) { results.add($0) }
    queue.submit(final(0, "anyone there"))
    await queue.finish()
    #expect(results.all.first?.result == .failure(.timedOut(0.3)))
    #expect(!alive(pid))
  }

  @Test func aMissingSetupNamesTheScriptThatFixesIt() {
    #expect {
      try OpusTranslator.Command.installed(["CAPTIONS_TRANSLATION_CACHE": "/nonexistent"])
    } throws: {
      "\($0)".contains("setup-opus.sh")
    }
  }
}

struct TranslationInputTests {
  /// The Opus-MT helper's sentence splitting, which needs none of its packages.
  @Test func aLineIsSplitIntoSentences() throws {
    let helper = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "translator")
    let python = Process()
    let output = Pipe()
    python.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    python.arguments = [
      "-I", "-B", "-c",
      "import json,sys; sys.path.insert(0, sys.argv[1]); import opus_helper; "
        + "print(json.dumps([opus_helper.sentences(a) for a in sys.argv[2:]]))",
      helper.path,
      "Already did. Are you serious? \"Yes.\" Go!",
      "Mr. Lane met J. Worthing at 5.30... and left",
      "i know i know and i feel awful",
    ]
    python.standardOutput = output
    try python.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    python.waitUntilExit()
    #expect(
      try JSONDecoder().decode([[String]].self, from: data) == [
        ["Already did.", "Are you serious?", "\"Yes.\"", "Go!"],
        ["Mr. Lane met J. Worthing at 5.30... and left"],
        ["i know i know and i feel awful"],
      ])
  }

  @Test func aTranscriptIsTheFinalLinesOfSavedOutput() {
    let saved = """
      [   0.00-   1.00]   ...  lag  0.10s  Hello
      [   0.00-   2.00] FINAL  lag  0.10s  Hello there.
      [   0.00-   2.00] ZH     after  0.20s  你好
      [   2.00-   3.00] FINAL  lag -0.01s  Bye.
      """
    #expect(Transcript.lines(saved) == ["Hello there.", "Bye."])
    #expect(Transcript.lines("One.\n\n  \nTwo.\n") == ["One.", "Two."])
  }

  @Test func opusRefusesAnythingButChinese() async {
    await #expect {
      try await TranslatorKind.opus.load(to: .japanese)
    } throws: {
      "\($0)".contains("Traditional Chinese")
    }
  }

  @Test func opusRefusesJapanese() async {
    await #expect {
      try await TranslatorKind.opus.load(from: .japanese)
    } throws: {
      "\($0)".contains("English")
    }
  }

  @Test func japaneseCanBeCaptionedAndTranslatedIntoEnglish() throws {
    let options = try Options(["--language", "ja", "--translate", "apple", "--to", "en"])
    #expect(options.language == .japanese)
    #expect(options.target == .english)
    #expect(try Options([]).language == .english)
    #expect(throws: Options.Problem.self) { try Options(["--language", "xx"]) }
    #expect(throws: Options.Problem.self) {
      try Options(["--language", "ja", "--translate", "apple", "--to", "ja"])
    }
    #expect(throws: Options.Problem.self) {
      try Options(["--translate", "apple", "--to", "en"])
    }
  }

  @Test func translationOptions() throws {
    #expect(try Options(["--translate", "apple"]).target == .traditionalChinese)
    #expect(try Options(["--translate", "apple", "--to", "ja"]).target == .japanese)
    #expect(throws: Options.Problem.self) { try Options(["--to", "ja"]) }
    #expect(throws: Options.Problem.self) { try Options(["--translate", "apple", "--to", "xx"]) }
    #expect(try Options(["--translate", "opus"]).translate == .opus)
    #expect(try Options(["--compare", "t.txt"]).compare == "t.txt")
    #expect(throws: Options.Problem.self) { try Options(["--translate", "bogus"]) }
    #expect(throws: Options.Problem.self) { try Options(["--compare", "t", "--file", "x"]) }
  }
}
