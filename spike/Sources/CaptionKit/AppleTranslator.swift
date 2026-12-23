import Foundation
import Translation

/// Apple's on-device Translation framework. Needs macOS 26 and an installed language pack.
public enum AppleTranslator {
  public static func installHint(_ target: TranslationTarget) -> String {
    let pack = target == .chinese ? "Chinese, Mandarin, Traditional" : "Japanese"
    return "install it in System Settings, General, Language & Region, Translation Languages "
      + "(English and \(pack)), then run again"
  }

  /// Fails, and never asks for a download, when the pack is not installed. On macOS 26.4 and later
  /// this asks for the high fidelity strategy, since accuracy matters most.
  public static func load(to target: TranslationTarget = .chinese) async throws -> any Translator {
    guard #available(macOS 26.0, *) else {
      throw TranslationProblem.unavailable("Apple translation needs macOS 26 or later")
    }
    let english = Locale.Language(identifier: "en")
    let other = Locale.Language(identifier: target.rawValue)
    let availability: LanguageAvailability
    if #available(macOS 26.4, *) {
      availability = LanguageAvailability(preferredStrategy: .highFidelity)
    } else {
      availability = LanguageAvailability()
    }
    switch await availability.status(from: english, to: other) {
    case .installed:
      break
    case .supported:
      throw TranslationProblem.notInstalled(
        "the English to \(target.name) language pack is not installed; \(installHint(target))")
    default:
      throw TranslationProblem.unavailable(
        "this Mac does not support English to \(target.name) translation")
    }
    let session: TranslationSession
    if #available(macOS 26.4, *) {
      session = TranslationSession(
        installedSource: english, target: other, preferredStrategy: .highFidelity)
    } else {
      session = TranslationSession(installedSource: english, target: other)
    }
    return Session(session, target)
  }

  @available(macOS 26.0, *)
  private final class Session: Translator, @unchecked Sendable {
    // Not Sendable. Callers translate one line at a time.
    nonisolated(unsafe) private let session: TranslationSession

    private let target: TranslationTarget

    init(_ session: TranslationSession, _ target: TranslationTarget) {
      self.session = session
      self.target = target
    }

    func translate(_ english: String) async throws -> String {
      do {
        return try await session.translate(english).targetText
      } catch TranslationError.notInstalled {
        throw TranslationProblem.notInstalled(
          "the language pack is not installed; \(installHint(target))")
      }
    }

    func close() { session.cancel() }
  }
}
