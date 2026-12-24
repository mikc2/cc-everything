import Foundation
import Translation

/// Apple's on-device Translation framework. Needs macOS 26 and an installed language pack.
public enum AppleTranslator {
  public static func installHint(
    _ target: TranslationTarget, from source: SpokenLanguage = .english
  ) -> String {
    return "install it in System Settings, General, Language & Region, Translation Languages "
      + "(\(source.name) and \(target.packName)), then run again"
  }

  /// Fails, and never asks for a download, when the pack is not installed. On macOS 26.4 and later
  /// this asks for the high fidelity strategy, since accuracy matters most.
  public static func load(
    from source: SpokenLanguage = .english, to target: TranslationTarget = .traditionalChinese
  ) async throws -> any Translator {
    guard #available(macOS 26.0, *) else {
      throw TranslationProblem.unavailable("Apple translation needs macOS 26 or later")
    }
    let spoken = Locale.Language(identifier: source.rawValue)
    let other = Locale.Language(identifier: target.rawValue)
    let availability: LanguageAvailability
    if #available(macOS 26.4, *) {
      availability = LanguageAvailability(preferredStrategy: .highFidelity)
    } else {
      availability = LanguageAvailability()
    }
    switch await availability.status(from: spoken, to: other) {
    case .installed:
      break
    case .supported:
      throw TranslationProblem.notInstalled(
        "the \(source.name) to \(target.name) language pack is not installed; "
          + installHint(target, from: source))
    default:
      throw TranslationProblem.unavailable(
        "this Mac does not support \(source.name) to \(target.name) translation")
    }
    let session: TranslationSession
    if #available(macOS 26.4, *) {
      session = TranslationSession(
        installedSource: spoken, target: other, preferredStrategy: .highFidelity)
    } else {
      session = TranslationSession(installedSource: spoken, target: other)
    }
    return Session(session, source, target)
  }

  @available(macOS 26.0, *)
  private final class Session: Translator, @unchecked Sendable {
    // Not Sendable. Callers translate one line at a time.
    nonisolated(unsafe) private let session: TranslationSession

    private let source: SpokenLanguage
    private let target: TranslationTarget

    init(_ session: TranslationSession, _ source: SpokenLanguage, _ target: TranslationTarget) {
      self.session = session
      self.source = source
      self.target = target
    }

    func translate(_ text: String) async throws -> String {
      do {
        return try await session.translate(text).targetText
      } catch TranslationError.notInstalled {
        throw TranslationProblem.notInstalled(
          "the language pack is not installed; \(installHint(target, from: source))")
      }
    }

    func close() { session.cancel() }
  }
}
