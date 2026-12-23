public struct Options: Sendable, Equatable {
  public var file: String?
  public var model: CaptionModel = .medium
  public var seconds: Double?

  public struct Problem: Error, CustomStringConvertible {
    public let description: String
  }

  public static let usage =
    "usage: captions [--file x.wav] [--model tiny|small|medium] [--seconds N]"

  public init(_ arguments: [String]) throws {
    var rest = arguments[...]
    while let flag = rest.popFirst() {
      guard ["--file", "--model", "--seconds"].contains(flag) else {
        throw Problem(description: "unknown argument \(flag)")
      }
      guard let value = rest.popFirst() else {
        throw Problem(description: "\(flag) needs a value")
      }
      switch flag {
      case "--file":
        file = value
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
  }
}
