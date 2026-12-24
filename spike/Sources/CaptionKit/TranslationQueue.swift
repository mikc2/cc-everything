/// What became of one final caption line.
public struct TranslatedLine: Sendable {
  public var source: CaptionEvent
  public var result: Result<String, TranslationProblem>
  /// Seconds the translator spent on it.
  public var took: Double
  /// Seconds from handing the line over to having the result, including the lines ahead of it.
  public var delay: Double
}

/// Translates final caption lines one at a time, in the order given, away from the caller's thread.
/// Each final line gets exactly one result, a translation or a problem.
public final class TranslationQueue: Sendable {
  private let lines: AsyncStream<(CaptionEvent, Double)>.Continuation
  private let worker: Task<Void, Never>
  private let onResult: @Sendable (TranslatedLine) -> Void

  /// A translator that takes longer than `timeout` seconds is closed, and later lines fail at once.
  public init(
    _ translator: any Translator, timeout: Double = 30,
    onResult: @escaping @Sendable (TranslatedLine) -> Void
  ) {
    let (stream, continuation) = AsyncStream.makeStream(of: (CaptionEvent, Double).self)
    lines = continuation
    self.onResult = onResult
    worker = Task(priority: .userInitiated) {
      var stuck: TranslationProblem?
      for await (line, queued) in stream {
        let started = HostClock.now()
        let result: Result<String, TranslationProblem>
        if let stuck {
          result = .failure(stuck)
        } else {
          result = await Self.translate(line.text, with: translator, within: timeout)
          if case .failure(.timedOut) = result {
            stuck = .unavailable("the translator stopped answering")
            translator.close()
          }
        }
        let now = HostClock.now()
        onResult(
          TranslatedLine(source: line, result: result, took: now - started, delay: now - queued))
      }
    }
  }

  /// Returns at once. Lines that may still change are ignored.
  public func submit(_ line: CaptionEvent) {
    guard line.isFinal else { return }
    if case .terminated = lines.yield((line, HostClock.now())) {
      let late = TranslationProblem.unavailable("the line arrived after translation had stopped")
      onResult(TranslatedLine(source: line, result: .failure(late), took: 0, delay: 0))
    }
  }

  /// Waits until every line submitted so far has its result.
  public func finish() async {
    lines.finish()
    await worker.value
  }

  private static func translate(
    _ text: String, with translator: any Translator, within timeout: Double
  ) async -> Result<String, TranslationProblem> {
    // A line can end with no words left in it.
    if text.isEmpty { return .success("") }
    do {
      let translated = try await translator.translate(text, within: timeout)
        .split(whereSeparator: \.isNewline).joined(separator: " ")
      if translated.isEmpty { return .failure(.unavailable("the translator returned nothing")) }
      return .success(translated)
    } catch let problem as TranslationProblem {
      return .failure(problem)
    } catch {
      return .failure(.unavailable(error.localizedDescription))
    }
  }
}
