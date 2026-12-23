import CaptionKit
import Foundation
import OpusKit

/// Runs every translator over the same saved transcript and prints a Markdown report.
enum Compare {
  private struct Run {
    var kind: TranslatorKind
    var load = 0.0
    var notRun: String?
    var settings = ""
    var lines: [TranslatedLine] = []
  }

  private final class Results: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [TranslatedLine] = []
    func add(_ line: TranslatedLine) { lock.withLock { lines.append(line) } }
    var all: [TranslatedLine] { lock.withLock { lines } }
  }

  /// False if a translator could not run, or missed a line.
  static func run(transcript: String) async throws -> Bool {
    let english = Transcript.lines(try String(contentsOfFile: transcript, encoding: .utf8))
    guard !english.isEmpty else {
      throw TranslationProblem.unavailable("no lines in \(transcript)")
    }
    var runs: [Run] = []
    for kind in TranslatorKind.allCases {
      runs.append(await run(kind, over: english))
    }
    report(runs, english: english, transcript: transcript)
    return runs.allSatisfy { run in
      run.notRun == nil && run.lines.allSatisfy { (try? $0.result.get()) != nil }
    }
  }

  private static func run(_ kind: TranslatorKind, over english: [String]) async -> Run {
    var run = Run(kind: kind)
    let started = HostClock.now()
    let translator: any Translator
    do { translator = try await kind.load() } catch {
      run.notRun = "\(error)"
      return run
    }
    defer { translator.close() }
    run.load = HostClock.now() - started
    run.settings = (translator as? OpusTranslator)?.settings ?? ""
    let results = Results()
    // One line at a time, so `took` is each line's own delay.
    let queue = TranslationQueue(translator) { results.add($0) }
    for (index, text) in english.enumerated() {
      queue.submit(
        CaptionEvent(
          line: UInt64(index), text: text, isFinal: true, start: 0, end: 0, lag: 0))
    }
    await queue.finish()
    run.lines = results.all
    return run
  }

  private static func report(_ runs: [Run], english: [String], transcript: String) {
    func row(_ cells: [String]) {
      let safe = cells.map { $0.replacingOccurrences(of: "|", with: "\\|") }
      print("| " + safe.joined(separator: " | ") + " |")
    }
    func seconds(_ value: Double) -> String { String(format: "%.3f", value) }
    func summary(_ name: String, _ value: (Run) -> String) {
      row([name] + runs.map { $0.notRun == nil ? value($0) : "NOT RUN" })
    }
    /// The lines after the first, which carries any warming up.
    func rest(_ run: Run) -> LagSummary? {
      LagSummary(run.lines.dropFirst().filter { (try? $0.result.get()) != nil }.map(\.took))
    }

    print("transcript: \(transcript) (\(english.count) lines)\n")
    for run in runs {
      if let why = run.notRun { print("\(run.kind.rawValue): NOT RUN: \(why)") }
      if !run.settings.isEmpty { print("\(run.kind.rawValue): \(run.settings)") }
    }
    print("")
    row(["seconds"] + runs.map(\.kind.rawValue))
    row(["---"] + runs.map { _ in "---" })
    summary("model load") { seconds($0.load) }
    summary("first line") { $0.lines.first.map { seconds($0.took) } ?? "-" }
    summary("later lines, median") { rest($0).map { seconds($0.median) } ?? "-" }
    summary("later lines, p90") { rest($0).map { seconds($0.p90) } ?? "-" }
    summary("later lines, max") { rest($0).map { seconds($0.max) } ?? "-" }
    summary("lines failed") { "\($0.lines.filter { (try? $0.result.get()) == nil }.count)" }
    print("")
    row(["#", "English"] + runs.flatMap { [$0.kind.rawValue, "s"] })
    row(["---", "---"] + runs.flatMap { _ in ["---", "---"] })
    for (index, text) in english.enumerated() {
      row(
        ["\(index + 1)", text]
          + runs.flatMap { run -> [String] in
            guard run.notRun == nil, index < run.lines.count else { return ["NOT RUN", "-"] }
            let line = run.lines[index]
            switch line.result {
            case .success(let chinese): return [chinese, seconds(line.took)]
            case .failure(let problem): return ["FAILED: \(problem)", "-"]
            }
          })
    }
  }
}
