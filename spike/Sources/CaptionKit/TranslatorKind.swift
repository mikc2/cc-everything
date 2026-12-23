/// What the English is translated into. Japanese is there to try Apple's translator with.
public enum TranslationTarget: String, Sendable {
  case chinese = "zh-Hant"
  case japanese = "ja"

  /// The label on each translated line of the output.
  public var tag: String { self == .chinese ? "ZH" : "JA" }
  public var name: String { self == .chinese ? "Traditional Chinese" : "Japanese" }
}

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
