/// Whether lines are captioned as the engine ends them or cut into short pieces.
public enum CaptionCut: String, CaseIterable, Sendable {
  case lines, pieces
}

/// Cuts the engine's long lines into short pieces while they are still being spoken, at a
/// sentence mark, a comma or the start of a clause (issue #19). For English only.
///
/// A piece is finished once two states of the line in a row agree on its words and newer words
/// follow them, and it never changes afterwards. What is left stays an open line. Pieces and open
/// lines have ids of their own: an open line keeps its id until a piece is cut from it, the piece
/// takes that id, and what is left takes a new one.
public struct LineSplitter: Sendable {
  /// A line this long or shorter is left for the engine to end.
  static let mostUncut = 16
  /// The fewest words in a piece cut before a clause.
  static let fewest = 8
  /// Where a piece is cut if nothing better has turned up.
  static let cap = 24
  /// Newer words that must follow a piece before it is cut.
  static let lookAhead = 4

  private static let clauseStarters: Set<String> = [
    "and", "but", "because", "so", "which", "who", "when", "where", "until",
  ]
  private static let otherStarters: Set<String> = [
    "that", "if", "then", "while", "after", "before", "whether", "or", "since",
  ]
  private static let subjects: Set<String> = ["i", "we", "he", "she", "they", "it", "you"]
  private static let titles: Set<String> = ["mr.", "mrs.", "ms.", "dr.", "st."]

  private struct EngineLine: Sendable {
    /// Words already sent as finished pieces, as they were then.
    var done: [String] = []
    /// The words of the state before, to see what has stayed the same.
    var before: [String] = []
    /// The id of the open line.
    var id: UInt64
    /// The open line has been sent, so it has to be finished or removed.
    var shown = false
  }

  private var lines: [UInt64: EngineLine] = [:]
  private var lastID: UInt64 = 0

  public init() {}

  /// What one state of an engine line comes to: the pieces it finishes, then the open line.
  public mutating func split(_ event: CaptionEvent) -> [CaptionEvent] {
    let words = event.text.split(whereSeparator: \.isWhitespace).map(String.init)
    var line = lines[event.line] ?? EngineLine(id: nextID())
    var rest = Array(words.dropFirst(Self.index(after: line.done, in: words)))
    let earlier = line.before.dropFirst(Self.index(after: line.done, in: line.before))
    line.before = words
    var agreed = zip(rest, earlier).prefix { Self.bare($0) == Self.bare($1) }.count
    var events: [CaptionEvent] = []

    while rest.count > Self.mostUncut {
      let available = event.isFinal ? Int.max : min(rest.count - Self.lookAhead, agreed)
      guard let cut = Self.cut(rest, available: available), cut < rest.count else { break }
      var piece = event
      piece.line = line.id
      piece.text = rest.prefix(cut).joined(separator: " ")
      piece.isFinal = true
      line.done += rest.prefix(cut)
      // Its share of the words is the best guess at where in the line's audio the piece ends.
      piece.end =
        event.start + (event.end - event.start)
        * min(1, Double(line.done.count) / Double(words.count))
      piece.lag = event.lag + (event.end - piece.end)
      events.append(piece)
      rest.removeFirst(cut)
      agreed -= cut
      line.id = nextID()
      line.shown = false
    }

    var open = event
    open.line = line.id
    open.text = rest.joined(separator: " ")
    if !rest.isEmpty {
      line.shown = true
      events.append(open)
    } else if line.shown {
      // The words it showed have gone, so it is removed: an empty final line.
      open.isFinal = true
      events.append(open)
      line.id = nextID()
      line.shown = false
    }
    lines[event.line] = event.isFinal ? nil : line
    return events
  }

  private mutating func nextID() -> UInt64 {
    lastID += 1
    return lastID
  }

  /// A word as it is compared: the engine changes capitals and punctuation as it goes.
  private static func bare(_ word: String) -> String {
    String(word.lowercased().filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "'" })
  }

  /// Where in `words` the text after `done` begins. The engine rewrites earlier words, adding
  /// and dropping some, so this finds the best match rather than counting.
  static func index(after done: [String], in words: [String]) -> Int {
    guard !done.isEmpty else { return 0 }
    let a = done.map(bare)
    let b = words.map(bare)
    let width = min(b.count, a.count + 12)
    // The edit distance from all of `done` to each length of the start of `words`.
    var previous = Array(0...width)
    for (i, word) in a.enumerated() {
      var current = [i + 1]
      for j in stride(from: 1, through: width, by: 1) {
        current.append(
          min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (word != b[j - 1] ? 1 : 0)))
      }
      previous = current
    }
    let best = previous.min() ?? 0
    var found = 0
    var gap = Int.max
    for (j, distance) in previous.enumerated() where distance == best && abs(j - a.count) < gap {
      found = j
      gap = abs(j - a.count)
    }
    return found
  }

  /// How many of `words` to cut off, if it can be told yet. Only the first `available` may be.
  static func cut(_ words: [String], available: Int) -> Int? {
    let count = words.count
    guard available > 0 else { return nil }
    func last(_ low: Int, where fits: (Int) -> Bool) -> Int? {
      let high = min(cap, available, count - 1)
      guard low <= high else { return nil }
      return (low...high).reversed().first(where: fits)
    }
    func ends(_ k: Int, _ marks: String) -> Bool {
      guard let mark = words[k - 1].last else { return false }
      return marks.contains(mark)
    }

    if let k = last(3, where: { ends($0, ".?!") && !isShortened(words[$0 - 1]) })
      ?? last(6, where: { ends($0, ",;:") })
    {
      return k
    }
    // A later mark is waited for until the cap has been looked at.
    if available < cap, available < count { return nil }
    let notAfter = clauseStarters.union(otherStarters)
    let notBeforeSubject = notAfter.union(["that", "as", "than", "like"])
    return last(fewest) {
      clauseStarters.contains(bare(words[$0])) && !notAfter.contains(bare(words[$0 - 1]))
    }
      ?? last(fewest) {
        let next = bare(words[$0])
        let here = bare(words[$0 - 1])
        return (otherStarters.contains(next) && !notAfter.contains(here))
          || (subjects.contains(next) && !notBeforeSubject.contains(here))
      }
      ?? (count > cap ? cap : nil)
  }

  /// A title or an initial, whose full stop ends no sentence.
  private static func isShortened(_ word: String) -> Bool {
    if titles.contains(word.lowercased()) { return true }
    return word.count == 2 && word.last == "." && word.first?.isUppercase == true && word != "I."
  }
}
