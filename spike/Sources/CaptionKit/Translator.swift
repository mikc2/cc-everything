import Dispatch
import Foundation

/// A caption line in, the same line in the reader's language out. Subprocesses and sessions stay
/// inside the adapters, and each one is made for one pair of languages.
public protocol Translator: Sendable {
  /// Callers translate one line at a time.
  func translate(_ text: String) async throws -> String
  /// Releases whatever the translator holds, and fails a translation still waiting. Safe to call
  /// twice.
  func close()
}

extension Translator {
  public func close() {}
}

public enum TranslationProblem: Error, Equatable, CustomStringConvertible {
  /// Why the translator cannot do this, in words for the user.
  case unavailable(String)
  /// The language pack is missing. The user can install it, so it is worth trying again.
  case notInstalled(String)
  case timedOut(Double)

  public var description: String {
    switch self {
    case .unavailable(let why), .notInstalled(let why): why
    case .timedOut(let seconds): String(format: "no answer after %g seconds", seconds)
    }
  }
}

extension Translator {
  /// `translate` with a deadline. A translator that misses it may still be busy, so close it.
  public func translate(_ text: String, within seconds: Double) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      let once = Once(continuation)
      Task {
        do { once.resume(.success(try await translate(text))) } catch {
          once.resume(.failure(error))
        }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
        once.resume(.failure(TranslationProblem.timedOut(seconds)))
      }
    }
  }
}

private final class Once: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<String, any Error>?

  init(_ continuation: CheckedContinuation<String, any Error>) {
    self.continuation = continuation
  }

  func resume(_ result: Result<String, any Error>) {
    let waiting = lock.withLock {
      defer { continuation = nil }
      return continuation
    }
    waiting?.resume(with: result)
  }
}
