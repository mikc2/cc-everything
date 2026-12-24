import CaptionKit

/// The translators `captions` can be asked for. The app's helper has only Apple's.
public enum TranslatorKind: String, CaseIterable, Sendable {
  case apple, opus

  public func load(to target: TranslationTarget = .traditionalChinese) async throws
    -> any Translator
  {
    switch self {
    case .apple:
      return try await AppleTranslator.load(to: target)
    case .opus:
      guard target == .traditionalChinese else {
        throw TranslationProblem.unavailable("Opus-MT only translates into Traditional Chinese")
      }
      return try await OpusTranslator.load(.installed())
    }
  }
}
