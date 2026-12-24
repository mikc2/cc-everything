/// The command line of `cc-helper`, the process the desktop app runs.
public struct HelperOptions: Sendable, Equatable {
  public enum Input: Sendable, Equatable {
    case file(String)
    /// The system audio tap, which can make macOS ask for permission. Never a default.
    case systemAudio
  }

  public var input: Input
  public var model: CaptionModel
  /// Nil when the reader's language is English, so there is nothing to translate.
  public var translateTo: TranslationTarget?

  public static let usage =
    "usage: cc-helper (--system-audio | --file x.wav) [--model tiny|small|medium] "
    + "[--translate-to en|\(TranslationTarget.allCases.map(\.rawValue).joined(separator: "|"))]"

  public struct Problem: Error, Equatable, CustomStringConvertible {
    public let description: String
  }

  public init(_ arguments: [String]) throws {
    var inputs: [Input] = []
    var model = CaptionModel.medium
    var translateTo: TranslationTarget? = .traditionalChinese
    var rest = arguments[...]
    while let flag = rest.popFirst() {
      switch flag {
      case "--system-audio":
        inputs.append(.systemAudio)
      case "--file", "--model", "--translate-to":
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
        default:
          translateTo = TranslationTarget(rawValue: value)
          guard translateTo != nil || value == "en" else {
            throw Problem(description: "unknown language \(value)")
          }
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
    self.translateTo = translateTo
  }
}
