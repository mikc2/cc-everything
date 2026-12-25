/// The command line of `cc-helper`, the process the desktop app runs.
public struct HelperOptions: Sendable, Equatable {
  public enum Input: Sendable, Equatable {
    case file(String)
    /// The system audio tap, which can make macOS ask for permission. Never a default.
    case systemAudio
  }

  public var input: Input
  public var model: CaptionModel
  /// The language heard.
  public var language: SpokenLanguage
  /// Nil when the reader's language is the one heard, so there is nothing to translate.
  public var translateTo: TranslationTarget?
  public var cut: CaptionCut

  public static let usage =
    "usage: cc-helper (--system-audio | --file x.wav) [--model tiny|small|medium] "
    + "[--language \(SpokenLanguage.allCases.map(\.rawValue).joined(separator: "|"))] "
    + "[--translate-to \(TranslationTarget.allCases.map(\.rawValue).joined(separator: "|"))] "
    + "[--cut \(CaptionCut.allCases.map(\.rawValue).joined(separator: "|"))]"

  public struct Problem: Error, Equatable, CustomStringConvertible {
    public let description: String
  }

  public init(_ arguments: [String]) throws {
    var inputs: [Input] = []
    var model = CaptionModel.medium
    var language = SpokenLanguage.english
    var translateTo = TranslationTarget.traditionalChinese
    var cut = CaptionCut.lines
    var rest = arguments[...]
    while let flag = rest.popFirst() {
      switch flag {
      case "--system-audio":
        inputs.append(.systemAudio)
      case "--file", "--model", "--language", "--translate-to", "--cut":
        guard let value = rest.popFirst() else {
          throw Problem(description: "\(flag) needs a value")
        }
        switch flag {
        case "--file":
          inputs.append(.file(value))
        case "--model":
          guard let chosen = CaptionModel(rawValue: value) else {
            throw Problem(description: "unknown model \(value)")
          }
          model = chosen
        case "--language":
          guard let chosen = SpokenLanguage(rawValue: value) else {
            throw Problem(description: "unknown spoken language \(value)")
          }
          language = chosen
        case "--cut":
          guard let chosen = CaptionCut(rawValue: value) else {
            throw Problem(description: "unknown cut \(value)")
          }
          cut = chosen
        default:
          guard let chosen = TranslationTarget(rawValue: value) else {
            throw Problem(description: "unknown language \(value)")
          }
          translateTo = chosen
        }
      default:
        throw Problem(description: "unknown argument \(flag)")
      }
    }
    guard inputs.count == 1 else {
      throw Problem(description: "give exactly one of --system-audio and --file")
    }
    input = inputs[0]
    self.model = model
    self.language = language
    self.cut = cut
    // Settled here, so that the order of the flags does not matter.
    self.translateTo = translateTo.rawValue == language.rawValue ? nil : translateTo
  }
}
