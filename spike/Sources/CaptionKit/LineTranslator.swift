import Foundation

/// Translates final lines while there is a translator to be had, and answers every one of them:
/// with the translation, or with nothing. A missing translator is looked for again and again, so
/// that a language pack installed while captions run is picked up. One that keeps failing is
/// replaced.
public final class LineTranslator: @unchecked Sendable {
  public typealias Load = @Sendable () async throws -> any Translator

  /// Lines in a row that must fail before the translator is given up on.
  static let failuresAllowed = 3

  private let load: Load
  private let retryEvery: Double
  private let timeout: Double
  private let onState: @Sendable (HelperMessage.TranslatorState) -> Void
  private let onTranslation: @Sendable (UInt64, String) -> Void

  private let lock = NSLock()
  // Guarded by `lock`.
  private var queue: TranslationQueue?
  /// Counts the queues given up on, whose late results say nothing about the present one.
  private var generation = 0
  private var failures = 0
  /// The last translator loaded well and then failed, so loading is no longer proof that it works.
  private var doubted = false
  private var reported: HelperMessage.TranslatorState?
  private var searching: Task<Void, Never>?
  private var finished = false

  public init(
    load: @escaping Load,
    retryEvery: Double = 5,
    timeout: Double = 30,
    onState: @escaping @Sendable (HelperMessage.TranslatorState) -> Void,
    onTranslation: @escaping @Sendable (UInt64, String) -> Void
  ) {
    self.load = load
    self.retryEvery = retryEvery
    self.timeout = timeout
    self.onState = onState
    self.onTranslation = onTranslation
  }

  /// Returns once the first attempt has succeeded or failed.
  public func start() async {
    if await attempt() { return }
    search()
  }

  /// Returns at once. Lines that may still change are ignored.
  public func submit(_ line: CaptionEvent) {
    guard line.isFinal else { return }
    if let queue = lock.withLock({ queue }) {
      queue.submit(line)
    } else {
      onTranslation(line.line, "")
    }
  }

  /// Stops looking, and waits for the lines already handed over.
  public func finish() async {
    let (queue, searching) = lock.withLock {
      finished = true
      return (self.queue, self.searching)
    }
    searching?.cancel()
    await queue?.finish()
  }

  private func search() {
    lock.withLock {
      guard !finished, searching == nil else { return }
      searching = Task { [weak self, retryEvery] in
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(retryEvery))
          guard let self, !Task.isCancelled else { return }
          if await self.attempt() { return }
        }
      }
    }
  }

  private func attempt() async -> Bool {
    do {
      let translator = try await load()
      let generation = lock.withLock { self.generation }
      let queue = TranslationQueue(translator, timeout: timeout) { [weak self] in
        self?.deliver($0, from: generation)
      }
      let proven = lock.withLock {
        self.queue = queue
        // With the queue, so that if it fails at once a new search can begin.
        searching = nil
        return !doubted
      }
      if proven { report(.ready) }
      return true
    } catch TranslationProblem.notInstalled {
      lock.withLock { doubted = false }
      report(.languagePackMissing)
    } catch {
      note("\(error)")
      report(.unavailable)
    }
    return false
  }

  private func deliver(_ line: TranslatedLine, from generation: Int) {
    switch line.result {
    case .success(let text):
      onTranslation(line.source.line, text)
      // A line with no words succeeds without the translator.
      if !text.isEmpty { worked(generation) }
    case .failure(let problem):
      note("line \(line.source.line) not translated: \(problem)")
      onTranslation(line.source.line, "")
      switch problem {
      case .notInstalled: replace(generation, .languagePackMissing)
      case .timedOut: replace(generation, .unavailable)
      case .unavailable:
        // One line may be at fault, but not several in a row.
        let hopeless = lock.withLock {
          guard generation == self.generation else { return false }
          failures += 1
          return failures >= Self.failuresAllowed
        }
        if hopeless { replace(generation, .unavailable) }
      }
    }
  }

  private func worked(_ generation: Int) {
    let current = lock.withLock {
      guard generation == self.generation else { return false }
      failures = 0
      doubted = false
      return true
    }
    if current { report(.ready) }
  }

  /// Drops a translator that has become useless and looks for another.
  private func replace(_ generation: Int, _ state: HelperMessage.TranslatorState) {
    let old: TranslationQueue? = lock.withLock {
      guard generation == self.generation else { return nil }
      defer { queue = nil }
      self.generation += 1
      failures = 0
      doubted = state == .unavailable
      return queue
    }
    guard let old else { return }
    Task { await old.finish() }
    report(state)
    search()
  }

  private func report(_ state: HelperMessage.TranslatorState) {
    let changed = lock.withLock {
      defer { reported = state }
      return reported != state
    }
    if changed { onState(state) }
  }

  private func note(_ message: String) {
    FileHandle.standardError.write(Data("cc-helper: \(message)\n".utf8))
  }
}
