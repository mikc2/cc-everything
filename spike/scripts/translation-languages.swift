// Which languages can this Mac translate English and Japanese captions into? Run with:
//   swift spike/scripts/translation-languages.swift
// It only asks. It downloads nothing and raises no permission prompt.
import Foundation
import Translation

let spoken = ["en", "ja"]
let targets = ["zh-Hans", "zh-Hant", "en", "ja", "ko", "es", "fr", "de", "it", "pt"]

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
for source in spoken {
  print("\n| \(source) to | high fidelity (what the app asks for) | default |")
  print("|---|---|---|")
  let from = Locale.Language(identifier: source)
  for target in targets where target != source {
    let other = Locale.Language(identifier: target)
    let high = await LanguageAvailability(preferredStrategy: .highFidelity)
      .status(from: from, to: other)
    let plain = await LanguageAvailability().status(from: from, to: other)
    print("| \(target) | \(word(high)) | \(word(plain)) |")
  }
}
