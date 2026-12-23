/// A saved English transcript.
public enum Transcript {
  /// The text of the `FINAL` lines in saved output of `captions`, or, if there are none, every
  /// line that is not blank.
  public static func lines(_ saved: String) -> [String] {
    let all = saved.split(whereSeparator: \.isNewline)
    let final = all.compactMap { line in
      line.firstMatch(of: /^\[[^\]]*\] FINAL +lag +-?[0-9.]+s  (.*)$/).map { String($0.1) }
    }
    let lines = final.isEmpty ? all.map(String.init) : final
    return lines.filter { !$0.allSatisfy(\.isWhitespace) }
  }
}
