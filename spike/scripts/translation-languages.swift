// Which languages can this Mac translate English captions into? Run with:
//   swift spike/scripts/translation-languages.swift
// It only asks. It downloads nothing and raises no permission prompt.
import Foundation
import Translation

let targets = ["zh-Hans", "zh-Hant", "ja", "ko", "es", "fr", "de", "it", "pt"]
let english = Locale.Language(identifier: "en")

func word(_ status: LanguageAvailability.Status) -> String {
  switch status {
  case .installed: "installed"
  case .supported: "supported, pack not installed"
  case .unsupported: "unsupported"
  @unknown default: "unknown"
  }
}

guard #available(macOS 26.4, *) else { fatalError("needs macOS 26.4 or later") }
print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
print("| English to | high fidelity (what the app asks for) | default |")
print("|---|---|---|")
for target in targets {
  let other = Locale.Language(identifier: target)
  let high = await LanguageAvailability(preferredStrategy: .highFidelity).status(from: english, to: other)
  let plain = await LanguageAvailability().status(from: english, to: other)
  print("| \(target) | \(word(high)) | \(word(plain)) |")
}
