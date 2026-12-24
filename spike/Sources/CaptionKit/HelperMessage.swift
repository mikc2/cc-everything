import Foundation

/// One thing `cc-helper` tells the app, as one line of JSON. The app's end is
/// `apps/desktop/src-tauri/src/captions.rs`.
public enum HelperMessage: Sendable, Equatable {
  public enum Status: String, Sendable {
    case loading, downloading, listening
    /// A file has been captioned to its end.
    case ended
  }

  public enum TranslatorState: String, Sendable {
    case ready, languagePackMissing, unavailable
  }

  public enum Audio: String, Sendable {
    /// Something has been heard.
    case sound
    /// Nothing but zeros, or nothing at all, since listening began.
    case silent
  }

  /// What an error is, so that the app can say it in the user's language.
  public enum ErrorCode: String, Sendable, CaseIterable {
    case modelLoad, modelNoSpace, modelDownload, modelOffline, modelSave, modelNetwork
    /// Speech recognition keeps failing.
    case speechFailing
  }

  case status(Status)
  case caption(line: UInt64, text: String, isFinal: Bool, lag: Double)
  /// Every final line gets exactly one. The text is empty if it cannot be translated.
  case translation(line: UInt64, text: String)
  case translator(TranslatorState)
  case audio(Audio)
  /// `message` is in English, for the log and for an app that does not know the code.
  case error(code: ErrorCode?, message: String)

  private struct Line: Encodable {
    var event: String
    var state: String?
    // A string: JavaScript cannot hold every 64-bit number.
    var id: String?
    var text: String?
    var final: Bool?
    var lag: Double?
    var message: String?
    var code: String?
  }

  /// The JSON, without a newline. It never contains one.
  public func encoded() throws -> Data {
    let line: Line =
      switch self {
      case .status(let state): Line(event: "status", state: state.rawValue)
      case .caption(let id, let text, let isFinal, let lag):
        Line(event: "caption", id: String(id), text: text, final: isFinal, lag: lag)
      case .translation(let id, let text):
        Line(event: "translation", id: String(id), text: text)
      case .translator(let state): Line(event: "translator", state: state.rawValue)
      case .audio(let state): Line(event: "audio", state: state.rawValue)
      case .error(let code, let message):
        Line(event: "error", message: message, code: code?.rawValue)
      }
    return try JSONEncoder().encode(line)
  }
}

/// Writes messages from any thread, whole lines only, each one as soon as it is sent.
public final class MessageWriter: @unchecked Sendable {
  private let lock = NSLock()
  private let output: FileHandle
  // Guarded by `lock`.
  private var complained = false

  public init(_ output: FileHandle) {
    self.output = output
  }

  public func send(_ message: HelperMessage) {
    do {
      var data = try message.encoded()
      data.append(0x0A)
      try lock.withLock { try output.write(contentsOf: data) }
    } catch {
      // The app has gone, which its closing of stdin deals with. Say so once.
      let first = lock.withLock {
        defer { complained = true }
        return !complained
      }
      if first {
        FileHandle.standardError.write(Data("cc-helper: could not report: \(error)\n".utf8))
      }
    }
  }
}
