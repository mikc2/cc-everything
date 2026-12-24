/// What captions are translated into: the reader's own language.
/// `scripts/translation-languages.swift` says which of these each spoken language can reach.
public enum TranslationTarget: String, Sendable, CaseIterable {
  case traditionalChinese = "zh-Hant"
  case simplifiedChinese = "zh-Hans"
  case english = "en"
  case japanese = "ja"
  case korean = "ko"
  case spanish = "es"
  case french = "fr"
  case german = "de"
  case italian = "it"
  case portuguese = "pt"

  /// The label on each translated line of the output.
  public var tag: String { String(rawValue.prefix(2)).uppercased() }

  public var name: String {
    switch self {
    case .traditionalChinese: "Traditional Chinese"
    case .simplifiedChinese: "Simplified Chinese"
    case .english: "English"
    case .japanese: "Japanese"
    case .korean: "Korean"
    case .spanish: "Spanish"
    case .french: "French"
    case .german: "German"
    case .italian: "Italian"
    case .portuguese: "Portuguese"
    }
  }

  /// What System Settings calls its language pack.
  public var packName: String {
    switch self {
    case .traditionalChinese: "Chinese, Mandarin, Traditional"
    case .simplifiedChinese: "Chinese, Mandarin, Simplified"
    default: name
    }
  }
}
