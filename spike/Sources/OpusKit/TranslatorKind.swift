import CaptionKit

/// The translators `captions` can be asked for. The app's helper has only Apple's.
public enum TranslatorKind: String, CaseIterable, Sendable {
  case apple, opus

  public func load(to target: TranslationTarget = .chinese) async throws -> any Translator {
    switch self {
    case .apple:
      return try await AppleTranslator.load(to: target)
    case .opus:
      guard target == .chinese else {
        throw TranslationProblem.unavailable("Opus-MT only translates into Traditional Chinese")
      }
      return try await OpusTranslator.load(.installed())
    }
  }
}
