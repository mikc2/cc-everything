import CaptionKit
import Foundation

/// Opus-MT through CTranslate2, in one helper process that lives as long as this object.
/// A spike: it runs a Python script out of the source tree. Set up with translator/setup-opus.sh.
public final class OpusTranslator: Translator, @unchecked Sendable {
  /// The program to run as the helper. See opus_helper.py for what it must speak.
  public struct Command: Sendable {
    public var executable: URL
    public var arguments: [String]

    public init(executable: URL, arguments: [String]) {
      self.executable = executable
      self.arguments = arguments
    }

    /// The helper with the model and Python that setup-opus.sh installed. The environment may
    /// move the cache (`CAPTIONS_TRANSLATION_CACHE`) or swap the script (`CAPTIONS_OPUS_HELPER`).
    public static func installed(
      _ environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> Command {
      let revision = "408d9bc410a388e1d9aef112a2daba955b945255"
      let cache =
        environment["CAPTIONS_TRANSLATION_CACHE"].map { URL(fileURLWithPath: $0) }
        ?? URL.cachesDirectory.appending(path: "cc-everything/translation")
      let python = cache.appending(path: "venv/bin/python")
      let model = cache.appending(path: "opus-ct2-\(revision)")
      for needed in [python, model.appending(path: "model.bin")]
      where !FileManager.default.fileExists(atPath: needed.path) {
        throw TranslationProblem.unavailable(
          "Opus-MT is not set up (\(needed.path) is missing); run spike/translator/setup-opus.sh")
      }
      let script =
        environment["CAPTIONS_OPUS_HELPER"]
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appending(path: "../../translator/opus_helper.py").standardized.path
      return Command(executable: python, arguments: ["-I", script, model.path, ">>cmn_Hant<<"])
    }
  }

  private struct Reply: Decodable {
    var ready: Bool?
    var id: Int?
    var text: String?
    var error: String?
    var computeType: String?
    var threads: Int?
  }

  private struct Request: Encodable {
    var id: Int
    var text: String
  }

  /// What the helper said about itself, for the record.
  public private(set) var settings = ""
  public var processID: Int32 { process.processIdentifier }

  private let process = Process()
  private let input = Pipe()
  private let replies = Replies()
  private let writing = DispatchQueue(label: "captions.opus.write")

  /// Starts the helper and waits for it to load the model.
  public static func load(_ command: Command, timeout: Double = 60) async throws -> OpusTranslator {
    let translator = try OpusTranslator(command)
    do {
      // The timer must not keep the translator alive.
      let replies = translator.replies
      let ready = try await withCheckedThrowingContinuation { continuation in
        replies.await(0, continuation)
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
          replies.resume(0, .failure(TranslationProblem.timedOut(timeout)))
        }
      }
      translator.settings = ready
    } catch {
      translator.close()
      throw TranslationProblem.unavailable("the Opus-MT helper did not start: \(error)")
    }
    return translator
  }

  private init(_ command: Command) throws {
    let output = Pipe()
    process.executableURL = command.executable
    process.arguments = command.arguments
    process.standardInput = input
    process.standardOutput = output
    // Writing to a helper that has died must be an error, not a SIGPIPE that ends this process.
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    try process.run()
    let reading = output.fileHandleForReading
    let replies = replies
    // Reads block, so they get a thread of their own.
    Thread.detachNewThread {
      var buffer = Data()
      while true {
        let more = reading.availableData
        if more.isEmpty { break }
        buffer.append(more)
        while let newline = buffer.firstIndex(of: 0x0A) {
          let line = buffer[buffer.startIndex..<newline]
          buffer.removeSubrange(buffer.startIndex...newline)
          guard let reply = try? JSONDecoder().decode(Reply.self, from: Data(line)) else {
            continue
          }
          if reply.ready == true {
            replies.resume(
              0,
              .success(
                "compute type \(reply.computeType ?? "?"), \(reply.threads ?? 0) threads"))
          } else if let id = reply.id {
            if let text = reply.text {
              replies.resume(id, .success(text))
            } else {
              replies.resume(
                id, .failure(TranslationProblem.unavailable(reply.error ?? "no text")))
            }
          }
        }
      }
      replies.end(TranslationProblem.unavailable("the Opus-MT helper has stopped"))
    }
  }

  deinit { close() }

  public func translate(_ english: String) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      let id = replies.next()
      // Fails at once if the helper is gone.
      guard replies.await(id, continuation) else { return }
      writing.async { [self] in
        do {
          var line = try JSONEncoder().encode(Request(id: id, text: english))
          line.append(0x0A)
          try input.fileHandleForWriting.write(contentsOf: line)
        } catch {
          replies.resume(
            id, .failure(TranslationProblem.unavailable("the Opus-MT helper has stopped")))
        }
      }
    }
  }

  /// Closes the helper's input, which ends it, and kills it if that does not.
  public func close() {
    guard replies.close() else { return }
    try? input.fileHandleForWriting.close()
    let deadline = HostClock.now() + 2
    while process.isRunning, HostClock.now() < deadline { usleep(10_000) }
    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    // Not `waitUntilExit`: called from a Swift task, it has blocked for ever after the helper
    // had already exited.
    while process.isRunning { usleep(10_000) }
  }
}

/// Who is waiting for which reply. Id 0 is the helper saying it is ready.
private final class Replies: @unchecked Sendable {
  private let lock = NSLock()
  private var waiting: [Int: CheckedContinuation<String, any Error>] = [:]
  private var early: [Int: Result<String, any Error>] = [:]
  private var ended: (any Error)?
  private var closed = false
  private var readied = false
  private var last = 0

  func next() -> Int {
    lock.withLock {
      last += 1
      return last
    }
  }

  /// False if there is nothing left to wait for, in which case the continuation is resumed.
  @discardableResult
  func await(_ id: Int, _ continuation: CheckedContinuation<String, any Error>) -> Bool {
    let now: Result<String, any Error>? = lock.withLock {
      if let arrived = early.removeValue(forKey: id) { return arrived }
      if let ended { return .failure(ended) }
      waiting[id] = continuation
      return nil
    }
    if let now { continuation.resume(with: now) }
    return now == nil
  }

  func resume(_ id: Int, _ result: Result<String, any Error>) {
    let continuation = lock.withLock {
      let found = waiting.removeValue(forKey: id)
      // The helper can be ready before anyone waits for it.
      if found == nil, id == 0, early[id] == nil, !readied { early[id] = result }
      if id == 0 { readied = true }
      return found
    }
    continuation?.resume(with: result)
  }

  /// Fails everyone waiting, now and later. The first reason given is the one kept.
  func end(_ error: any Error) {
    let (left, reason) = lock.withLock {
      let left = waiting
      waiting = [:]
      ended = ended ?? error
      return (left, ended ?? error)
    }
    for continuation in left.values { continuation.resume(throwing: reason) }
  }

  /// `end`, for `close`. True only the first time.
  func close() -> Bool {
    let first = lock.withLock {
      defer { closed = true }
      return !closed
    }
    if first { end(TranslationProblem.unavailable("the translator is closed")) }
    return first
  }
}
