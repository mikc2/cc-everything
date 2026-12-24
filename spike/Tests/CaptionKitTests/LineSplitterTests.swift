import Testing

@testable import CaptionKit

struct LineSplitterTests {
  private let long =
    "I wanted to do something special for my parents this year because they never want us to "
    + "spend any money on them and they have been married for a very long time now"

  private func said(_ text: String, line: UInt64 = 7, final: Bool = false) -> CaptionEvent {
    CaptionEvent(line: line, text: text, isFinal: final, start: 0, end: 10, lag: 0.5)
  }

  private func seen(_ events: [CaptionEvent]) -> [String] {
    events.map { "\($0.line) \($0.isFinal ? "final" : "open") \($0.text)" }
  }

  @Test func aShortLineIsLeftForTheEngineToEnd() {
    var splitter = LineSplitter()
    #expect(seen(splitter.split(said("so we left"))) == ["1 open so we left"])
    #expect(seen(splitter.split(said("So we left.", final: true))) == ["1 final So we left."])
    #expect(seen(splitter.split(said("Then", line: 8))) == ["2 open Then"])
  }

  @Test func aLongLineIsCutOnceTwoStatesAgree() throws {
    var splitter = LineSplitter()
    // The first state has nothing to agree with.
    #expect(splitter.split(said(long)).map(\.isFinal) == [false])
    let events = splitter.split(said(long))
    #expect(
      seen(events) == [
        "1 final I wanted to do something special for my parents this year because they never "
          + "want us to spend any money on them",
        "2 open and they have been married for a very long time now",
      ])
  }

  @Test func thePiecesAndTheRestMakeUpTheLine() {
    var splitter = LineSplitter()
    _ = splitter.split(said(long))
    var events = splitter.split(said(long))
    events += splitter.split(said(long + " indeed", final: true))
    let finished = events.filter(\.isFinal)
    #expect(finished.map(\.text).joined(separator: " ") == long + " indeed")
    #expect(Set(finished.map(\.line)).count == finished.count)
  }

  @Test func aFinishedPieceIsNotSentAgainWhenTheEngineRewritesIt() {
    var splitter = LineSplitter()
    _ = splitter.split(said(long))
    _ = splitter.split(said(long))
    let rewritten = long.replacingOccurrences(of: "to do something", with: "to really do a thing")
    let texts = splitter.split(said(rewritten, final: true)).map(\.text)
    #expect(texts.allSatisfy { !$0.contains("parents") })
    #expect(texts.first?.hasPrefix("and they") == true)
  }

  @Test func anOpenLineWhoseWordsGoIsRemoved() {
    var splitter = LineSplitter()
    _ = splitter.split(said(long))
    _ = splitter.split(said(long))
    let kept =
      "I wanted to do something special for my parents this year because they never want us to "
      + "spend any money on them"
    #expect(seen(splitter.split(said(kept, final: true))) == ["2 final "])
  }

  @Test func aPieceCutBehindTheNewestWordReportsALongerLag() throws {
    var splitter = LineSplitter()
    _ = splitter.split(said(long))
    let events = splitter.split(said(long))
    let piece = try #require(events.first)
    #expect(piece.end < 10)
    #expect(piece.lag > 0.5)
    #expect(events.last?.lag == 0.5)
  }

  @Test func aTitleOrAnInitialEndsNoSentence() {
    for word in ["Dr.", "Mrs.", "J."] {
      let words = "we went to see \(word) Wong on the hill behind the old school by the river"
        .split(separator: " ").map(String.init)
      #expect(LineSplitter.cut(words, available: words.count) != 5, "\(word)")
    }
    let sentence = "we went to see them. Then we came home".split(separator: " ").map(String.init)
    #expect(LineSplitter.cut(sentence, available: sentence.count) == 5)
  }

  @Test func theCutIsAChoiceAndTheEnginesLinesAreTheDefault() throws {
    #expect(try HelperOptions(["--file", "a.wav"]).cut == .lines)
    #expect(try HelperOptions(["--file", "a.wav", "--cut", "pieces"]).cut == .pieces)
    #expect(throws: HelperOptions.Problem.self) {
      try HelperOptions(["--file", "a.wav", "--cut", "words"])
    }
  }
}
