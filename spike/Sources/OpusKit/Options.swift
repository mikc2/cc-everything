import CaptionKit

public struct Options: Sendable, Equatable {
  public var file: String?
  public var model: CaptionModel = .medium
  public var language: SpokenLanguage = .english
  public var seconds: Double?
  /// Translate final lines with this one.
  public var translate: TranslatorKind?
  /// What `translate` translates into.
  public var target: TranslationTarget = .traditionalChinese
  /// Run every translator over this saved transcript, instead of captioning.
  public var compare: String?

  public struct Problem: Error, CustomStringConvertible {
    public let description: String
  }

  public static let usage =
    """
    usage: captions [--file x.wav] [--language en|ja] [--model tiny|small|medium] [--seconds N] [--translate apple|opus [--to zh-Hant|zh-Hans|en|ja|ko|es|fr|de|it|pt]]
           captions --compare transcript.txt
    """

  public init(_ arguments: [String]) throws {
    if arguments.contains("--compare"), arguments.count != 2 {
      throw Problem(description: "--compare takes a transcript and nothing else")
    }
    var rest = arguments[...]
    while let flag = rest.popFirst() {
      let flags = [
        "--file", "--language", "--model", "--seconds", "--translate", "--to", "--compare",
      ]
      guard flags.contains(flag) else {
        throw Problem(description: "unknown argument \(flag)")
      }
      guard let value = rest.popFirst() else {
        throw Problem(description: "\(flag) needs a value")
      }
      switch flag {
      case "--file":
        file = value
      case "--compare":
        compare = value
      case "--translate":
        guard let chosen = TranslatorKind(rawValue: value) else {
          throw Problem(description: "unknown translator \(value)")
        }
        translate = chosen
      case "--to":
        guard let chosen = TranslationTarget(rawValue: value) else {
          throw Problem(description: "unknown language \(value)")
        }
        target = chosen
      case "--language":
        guard let chosen = SpokenLanguage(rawValue: value) else {
          throw Problem(description: "unknown spoken language \(value)")
        }
        language = chosen
      case "--model":
        guard let chosen = CaptionModel(rawValue: value) else {
          throw Problem(description: "unknown model \(value)")
        }
        model = chosen
      default:
        guard let number = Double(value), number > 0, number.isFinite else {
          throw Problem(description: "--seconds needs a positive number")
        }
        seconds = number
      }
    }
    if arguments.contains("--to"), translate == nil {
      throw Problem(description: "--to needs --translate")
    }
    if translate != nil, target.rawValue == language.rawValue {
      throw Problem(description: "there is nothing to translate from \(language.name) into itself")
    }
  }
}
