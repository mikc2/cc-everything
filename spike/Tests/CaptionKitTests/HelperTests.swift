import Foundation
import MoonshineVoice
import Testing

@testable import CaptionKit

private func line(_ id: UInt64, _ text: String, isFinal: Bool = true) -> CaptionEvent {
  CaptionEvent(line: id, text: text, isFinal: isFinal, start: 0, end: 1, lag: 0.25)
}

private final class Said: @unchecked Sendable {
  private let lock = NSLock()
  private var states: [HelperMessage.TranslatorState] = []
  private var translations: [String] = []

  func state(_ state: HelperMessage.TranslatorState) { lock.withLock { states.append(state) } }
  func translation(_ id: UInt64, _ text: String) {
    lock.withLock { translations.append("\(id):\(text)") }
  }

  var all: (states: [HelperMessage.TranslatorState], translations: [String]) {
    lock.withLock { (states, translations) }
  }

  func wait(for check: @escaping ([HelperMessage.TranslatorState], [String]) -> Bool) async throws {
    for _ in 0..<500 {
      let now = all
      if check(now.states, now.translations) { return }
      try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("still \(all) after 5 s")
  }
}

/// Fails to load with each of `problems` in turn, then gives `translator`.
private final class Loads: @unchecked Sendable {
  private let lock = NSLock()
  private var problems: [TranslationProblem]
  private let translator: any Translator

  init(_ problems: [TranslationProblem], then translator: any Translator = Shout()) {
    self.problems = problems
    self.translator = translator
  }

  func load() throws -> any Translator {
    try lock.withLock {
      if problems.isEmpty { return translator }
      throw problems.removeFirst()
    }
  }
}

private struct Shout: Translator {
  func translate(_ english: String) async throws -> String { english.uppercased() }
}

private final class Fails: Translator, @unchecked Sendable {
  private let problem: TranslationProblem
  init(_ problem: TranslationProblem) { self.problem = problem }
  func translate(_ english: String) async throws -> String { throw problem }
}

/// Fails on the lines given and shouts the rest.
private struct FailsOn: Translator {
  let lines: Set<String>
  func translate(_ english: String) async throws -> String {
    if lines.contains(english) { throw TranslationProblem.unavailable("refused") }
    return english.uppercased()
  }
}

/// Gives each of `translators` in turn, then the last of them again and again.
private final class Turns: @unchecked Sendable {
  private let lock = NSLock()
  private var translators: [any Translator]
  private var count = 0

  init(_ translators: [any Translator]) { self.translators = translators }

  func load() -> any Translator {
    lock.withLock {
      count += 1
      return translators.count > 1 ? translators.removeFirst() : translators[0]
    }
  }

  func wait(for loads: Int) async throws {
    for _ in 0..<500 {
      if lock.withLock({ count >= loads }) {
        // The load has been asked for; let its translator be taken up.
        try await Task.sleep(for: .milliseconds(100))
        return
      }
      try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("not loaded \(loads) times in 5 s")
  }
}

private func translator(_ loads: Loads, _ said: Said) -> LineTranslator {
  LineTranslator(
    load: { try loads.load() }, retryEvery: 0.02,
    onState: { said.state($0) }, onTranslation: { said.translation($0, $1) })
}

struct LineTranslatorTests {
  @Test func finalLinesAreTranslatedAndOthersAreNot() async throws {
    let said = Said()
    let lines = translator(Loads([]), said)
    await lines.start()
    lines.submit(line(1, "one", isFinal: false))
    lines.submit(line(1, "one"))
    lines.submit(line(2, "two"))
    await lines.finish()
    #expect(said.all.states == [.ready])
    #expect(said.all.translations == ["1:ONE", "2:TWO"])
  }

  @Test func withoutALanguagePackLinesGetNothingUntilItIsInstalled() async throws {
    let said = Said()
    let missing = TranslationProblem.notInstalled("no pack")
    let lines = translator(Loads([missing, missing, missing]), said)
    await lines.start()
    #expect(said.all.states == [.languagePackMissing])
    lines.submit(line(1, "one"))
    #expect(said.all.translations == ["1:"])
    // It is found once it is there, and the same news is not told twice.
    try await said.wait { states, _ in states == [.languagePackMissing, .ready] }
    lines.submit(line(2, "two"))
    await lines.finish()
    #expect(said.all.translations == ["1:", "2:TWO"])
  }

  @Test func aTranslatorThatCannotBeHadIsSaidToBeUnavailable() async {
    let said = Said()
    let lines = translator(Loads([.unavailable("not on this Mac")]), said)
    await lines.start()
    await lines.finish()
    #expect(said.all.states == [.unavailable])
  }

  @Test func aPackRemovedMidRunIsReportedAndLookedForAgain() async throws {
    let said = Said()
    let lines = translator(Loads([], then: Fails(.notInstalled("gone"))), said)
    await lines.start()
    lines.submit(line(1, "one"))
    try await said.wait { states, _ in states == [.ready, .languagePackMissing, .ready] }
    await lines.finish()
    #expect(said.all.translations == ["1:"])
  }

  @Test func oneFailedLineKeepsTheTranslator() async {
    let said = Said()
    let lines = translator(Loads([], then: Fails(.unavailable("refused"))), said)
    await lines.start()
    lines.submit(line(1, "one"))
    lines.submit(line(2, "two"))
    await lines.finish()
    #expect(said.all.states == [.ready])
    #expect(said.all.translations == ["1:", "2:"])
  }

  @Test func failuresWithSuccessesBetweenKeepTheTranslator() async {
    let said = Said()
    let lines = translator(Loads([], then: FailsOn(lines: ["bad"])), said)
    await lines.start()
    for (id, text) in ["bad", "bad", "good", "bad", "bad"].enumerated() {
      lines.submit(line(UInt64(id), text))
    }
    await lines.finish()
    #expect(said.all.states == [.ready])
    #expect(said.all.translations == ["0:", "1:", "2:GOOD", "3:", "4:"])
  }

  @Test func aTranslatorThatKeepsFailingIsReportedAndReplaced() async throws {
    let said = Said()
    let broken = Fails(.unavailable("refused"))
    let turns = Turns([broken, broken, Shout()])
    let lines = LineTranslator(
      load: { turns.load() }, retryEvery: 0.02,
      onState: { said.state($0) }, onTranslation: { said.translation($0, $1) })
    await lines.start()
    for id in 1...3 { lines.submit(line(UInt64(id), "a")) }
    // The next one loads just as well, which proves nothing, and fails just the same.
    try await turns.wait(for: 2)
    #expect(said.all.states == [.ready, .unavailable])
    for id in 4...6 { lines.submit(line(UInt64(id), "b")) }
    try await turns.wait(for: 3)
    #expect(said.all.states == [.ready, .unavailable])
    lines.submit(line(7, "c"))
    await lines.finish()
    #expect(said.all.states == [.ready, .unavailable, .ready])
    #expect(said.all.translations == ["1:", "2:", "3:", "4:", "5:", "6:", "7:C"])
  }
}

/// Answers every request with an error, or with some data and then an error.
private final class BadNetwork: URLProtocol, @unchecked Sendable {
  static func configuration(_ code: URLError.Code, partway: Bool) -> URLSessionConfiguration {
    let configuration = URLSessionConfiguration.speechModelDownload
    configuration.protocolClasses = [BadNetwork.self]
    configuration.httpAdditionalHeaders = [
      "X-Code": String(code.rawValue), "X-Partway": String(partway),
    ]
    return configuration
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}

  override func startLoading() {
    let code = Int(request.value(forHTTPHeaderField: "X-Code") ?? "") ?? 0
    if request.value(forHTTPHeaderField: "X-Partway") == "true", let url = request.url,
      let response = HTTPURLResponse(
        url: url, statusCode: 200, httpVersion: "HTTP/1.1",
        headerFields: ["Content-Length": "1000000"])
    {
      client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data(count: 1000))
    }
    client?.urlProtocol(self, didFailWithError: URLError(URLError.Code(rawValue: code)))
  }
}

struct SpeechModelDownloadTests {
  /// Into a folder of its own, so the models already on this Mac are not touched.
  private func problem(_ download: URLSessionConfiguration) async throws -> SpeechModelProblem {
    let scratch = FileManager.default.temporaryDirectory
      .appendingPathComponent("captions-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: scratch) }
    let problem = await #expect(throws: SpeechModelProblem.self) {
      _ = try await Captioner.load(
        model: .medium, cacheDirectory: scratch,
        download: download, onEvent: { _ in })
    }
    return try #require(problem)
  }

  @Test func aFailedDownloadIsToldPlainly() async throws {
    let offline = try await problem(
      BadNetwork.configuration(.notConnectedToInternet, partway: false))
    #expect(offline.description.contains("offline"))
    #expect(offline.code == .modelOffline)
    let lost = try await problem(
      BadNetwork.configuration(.networkConnectionLost, partway: true))
    #expect(lost.description.contains("internet connection"))
    #expect(lost.code == .modelNetwork)
    // A proxy that is not there fails with an error of another kind.
    let proxy = URLSessionConfiguration.speechModelDownload
    proxy.connectionProxyDictionary = [
      "HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 9,
    ]
    let refused = try await problem(proxy)
    #expect(refused.description.contains("internet connection"))
    for text in [offline.description, lost.description, refused.description] {
      #expect(text.count < 100)
      #expect(!text.contains("http") && !text.contains("NSURL") && !text.contains("/"))
    }
  }

  @Test func aSlowLinkHasTimeAndNoLinkFailsAtOnce() {
    let configuration = URLSessionConfiguration.speechModelDownload
    // The medium model's largest file at 1 Mbit/s.
    #expect(configuration.timeoutIntervalForResource > 147_137_432 * 8 / 1_000_000)
    #expect(!configuration.waitsForConnectivity)
    #expect(configuration.timeoutIntervalForRequest <= 60)
  }
}

struct HelperTests {
  @Test func theSystemTapIsNeverTheDefault() throws {
    #expect(throws: HelperOptions.Problem.self) { try HelperOptions([]) }
    #expect(throws: HelperOptions.Problem.self) { try HelperOptions(["--model", "tiny"]) }
    #expect(throws: HelperOptions.Problem.self) {
      try HelperOptions(["--file", "a.wav", "--system-audio"])
    }
    #expect(throws: HelperOptions.Problem.self) { try HelperOptions(["--file"]) }
    #expect(throws: HelperOptions.Problem.self) { try HelperOptions(["--system"]) }
    #expect(
      throws: HelperOptions.Problem.self
    ) { try HelperOptions(["--file", "a.wav", "--model", "huge"]) }
    let file = try HelperOptions(["--file", "a.wav"])
    #expect(file.input == .file("a.wav"))
    #expect(file.model == .medium)
    let tap = try HelperOptions(["--system-audio", "--model", "small"])
    #expect(tap.input == .systemAudio)
    #expect(tap.model == .small)
  }

  @Test func theReadersLanguageIsTraditionalChineseUnlessNamed() throws {
    func target(_ language: String) throws -> TranslationTarget? {
      try HelperOptions(["--file", "a.wav", "--translate-to", language]).translateTo
    }
    #expect(try HelperOptions(["--file", "a.wav"]).translateTo == .traditionalChinese)
    #expect(try target("zh-Hans") == .simplifiedChinese)
    #expect(try target("pt") == .portuguese)
    // English needs no translator.
    #expect(try target("en") == nil)
    #expect(throws: HelperOptions.Problem.self) { try target("xx") }
    #expect(throws: HelperOptions.Problem.self) {
      try HelperOptions(["--file", "a.wav", "--translate-to"])
    }
  }

  @Test func theLanguageHeardIsEnglishUnlessNamed() throws {
    #expect(try HelperOptions(["--file", "a.wav"]).language == .english)
    #expect(try HelperOptions(["--file", "a.wav", "--language", "ja"]).language == .japanese)
    #expect(throws: HelperOptions.Problem.self) {
      try HelperOptions(["--file", "a.wav", "--language", "ko"])
    }
    #expect(throws: HelperOptions.Problem.self) {
      try HelperOptions(["--file", "a.wav", "--language"])
    }
  }

  @Test(arguments: [
    ("en", "en", nil), ("ja", "ja", nil), ("ja", "en", TranslationTarget.english),
    ("en", "ja", .japanese), ("ja", "zh-Hant", .traditionalChinese),
  ])
  func nothingIsTranslatedIntoTheLanguageHeard(
    spoken: String, native: String, expected: TranslationTarget?
  ) throws {
    let file = ["--file", "a.wav"]
    let first = try HelperOptions(file + ["--language", spoken, "--translate-to", native])
    let last = try HelperOptions(file + ["--translate-to", native, "--language", spoken])
    #expect(first.translateTo == expected)
    #expect(last.translateTo == expected)
  }

  @Test func japaneseHasNoMediumModelSoTheSmallOneStandsIn() {
    #expect(CaptionModel.medium.arch(for: .japanese) == .smallStreaming)
    #expect(CaptionModel.small.arch(for: .japanese) == .smallStreaming)
    #expect(CaptionModel.tiny.arch(for: .japanese) == .tinyStreaming)
    #expect(CaptionModel.medium.arch(for: .english) == .mediumStreaming)
  }

  @Test func spacesAreTakenFromBetweenJapaneseCharactersOnly() {
    let japanese = SpokenLanguage.japanese
    #expect(japanese.tidied(" もう昼 になって、 眺めながら 来月 ") == "もう昼になって、眺めながら来月")
    #expect(japanese.tidied("これは New York の話") == "これは New York の話")
    #expect(SpokenLanguage.english.tidied(" two words ") == "two words")
  }

  @Test func theHintNamesTheLanguageHeard() {
    let hint = AppleTranslator.installHint(.english, from: .japanese)
    #expect(hint.contains("Japanese and English"))
  }

  @Test func eachLanguageNamesItsOwnPack() {
    #expect(
      AppleTranslator.installHint(.simplifiedChinese).contains("Chinese, Mandarin, Simplified"))
    #expect(AppleTranslator.installHint(.korean).contains("English and Korean"))
    #expect(TranslationTarget.traditionalChinese.tag == "ZH")
  }

  @Test func eachMessageIsOneLineOfJson() throws {
    func json(_ message: HelperMessage) throws -> [String: AnyHashable] {
      let data = try message.encoded()
      #expect(!data.contains(0x0A))
      return try #require(
        JSONSerialization.jsonObject(with: data) as? [String: AnyHashable])
    }
    // A number this big must survive, which as a JSON number it would not in the app's window.
    let caption = try json(
      .caption(line: 18_446_744_073_709_551_615, text: "a\nb \"c\"", isFinal: true, lag: 0.5))
    #expect(
      caption == [
        "event": "caption", "id": "18446744073709551615", "text": "a\nb \"c\"", "final": true,
        "lag": 0.5,
      ])
    #expect(
      try json(.translation(line: 7, text: "")) == ["event": "translation", "id": "7", "text": ""])
    #expect(try json(.status(.listening)) == ["event": "status", "state": "listening"])
    #expect(
      try json(.translator(.languagePackMissing))
        == ["event": "translator", "state": "languagePackMissing"])
    #expect(try json(.audio(.silent)) == ["event": "audio", "state": "silent"])
    #expect(try json(.error(code: nil, message: "no")) == ["event": "error", "message": "no"])
    #expect(
      try json(.error(code: .speechFailing, message: "no"))
        == ["event": "error", "code": "speechFailing", "message": "no"])
  }

  private func chunk(_ value: Float) -> AudioChunk {
    AudioChunk(samples: [Float](repeating: value, count: 160), sampleRate: 16_000, time: 0)
  }

  @Test func silenceIsReportedOnlyIfNothingWasEverHeard() {
    var quiet = HearingWatch(startedAt: 0, patience: 5)
    quiet.record(chunk(0), now: 1)
    #expect(quiet.news(now: 4.9) == nil)
    #expect(quiet.news(now: 5) == .silent)
    #expect(quiet.news(now: 6) == nil)
    quiet.record(chunk(0.1), now: 7)
    #expect(quiet.news(now: 7) == .sound)

    var played = HearingWatch(startedAt: 0, patience: 5)
    played.record(chunk(0.1), now: 1)
    #expect(played.news(now: 1) == .sound)
    // A paused video is all zeros too.
    played.record(chunk(0), now: 60)
    #expect(played.news(now: 60) == nil)

    // No callbacks at all is silence as well.
    var dead = HearingWatch(startedAt: 0, patience: 5)
    #expect(dead.news(now: 5) == .silent)
  }
}
