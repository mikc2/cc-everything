/// What the English is translated into. Japanese is there to try Apple's translator with.
public enum TranslationTarget: String, Sendable {
  case chinese = "zh-Hant"
  case japanese = "ja"

  /// The label on each translated line of the output.
  public var tag: String { self == .chinese ? "ZH" : "JA" }
  public var name: String { self == .chinese ? "Traditional Chinese" : "Japanese" }
}
