import Foundation
import MoonshineVoice

/// The language heard. It is chosen by hand, and each one has a model of its own.
public enum SpokenLanguage: String, CaseIterable, Sendable {
  case english = "en"
  case japanese = "ja"

  public var name: String {
    switch self {
    case .english: "English"
    case .japanese: "Japanese"
    }
  }

  /// The engine's words as a caption line. Japanese is written without spaces between words, but
  /// the engine leaves one now and then, mostly in a line it was made to cut.
  func tidied(_ words: String) -> String {
    let line = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard self == .japanese else { return line }
    // Only between two Japanese characters: Latin words among them keep their spaces.
    return line.replacing(
      /([\u{3000}-\u{30FF}\u{3400}-\u{9FFF}\u{FF00}-\u{FFEF}])\s+(?=[\u{3000}-\u{30FF}\u{3400}-\u{9FFF}\u{FF00}-\u{FFEF}])/
    ) { String($0.1) }
  }
}

public enum CaptionModel: String, CaseIterable, Sendable {
  case tiny, small, medium

  /// Japanese has no medium streaming model, so `medium` hears it with the small one.
  func arch(for language: SpokenLanguage) -> ModelArch {
    switch self {
    case .tiny: .tinyStreaming
    case .small: .smallStreaming
    case .medium: language == .japanese ? .smallStreaming : .mediumStreaming
    }
  }
}

/// Speech in one language in, caption lines out. Owns the model, its thread and the audio clock.
public final class Captioner: @unchecked Sendable {
  private let transcriber: Transcriber
  private let stream: MoonshineVoice.Stream
  private let queue = DispatchQueue(label: "captions.model", qos: .userInitiated)
  private let onEvent: @Sendable (CaptionEvent) -> Void
  private let onError: @Sendable (String) -> Void
  private let idleSilence: Bool
  private let language: SpokenLanguage

  // Guarded by `lock`.
  private let lock = NSLock()
  private var lastArrival: Double?
  private var waiting = 0.0
  private var worstWaiting = 0.0

  // Only touched on `queue`.
  private var timeline = AudioTimeline()
  private var openLines: Set<UInt64> = []
  private var doneLines: Set<UInt64> = []
  /// Set when long lines are cut into pieces. The engine's line ids end here.
  private var splitter: LineSplitter?
  private var silenceFed = 0.0
  private var sampleRate = 16_000
  private var timer: DispatchSourceTimer?
  private var finished = false

  /// Downloads the model if needed (to the user's cache) and loads it.
  ///
  /// `idleSilence` closes a line whose audio stops arriving, as happens when a player pauses.
  /// Throws ``SpeechModelProblem`` if the model cannot be had.
  public static func load(
    model: CaptionModel,
    language: SpokenLanguage = .english,
    cut: CaptionCut = .lines,
    idleSilence: Bool = true,
    cacheDirectory: URL? = nil,
    download: URLSessionConfiguration = .speechModelDownload,
    onDownload: (@Sendable (String) -> Void)? = nil,
    onError: @escaping @Sendable (String) -> Void = { _ in },
    onEvent: @escaping @Sendable (CaptionEvent) -> Void
  ) async throws -> Captioner {
    var options = [
      TranscriberOption(name: "return_audio_data", value: "false"),
      // The engine has a second 0.5 s gate of its own. Small chunks can fall just short of
      // it and wait another half second, so only the stream's `updateInterval` should decide.
      TranscriberOption(name: "transcription_interval", value: "0.2"),
    ]
    if language == .japanese {
      // The engine gives up on a line at this many tokens a second of audio, 6.5 unless told.
      // Its options reference asks for about 13 for many languages not in Latin script.
      options.append(TranscriberOption(name: "max_tokens_per_second", value: "13.0"))
    }
    let transcriber: Transcriber
    do {
      transcriber = try await Transcriber.load(
        language: language.rawValue, modelArch: model.arch(for: language),
        cacheDirectory: cacheDirectory, options: options,
        downloader: AssetDownloader(session: URLSession(configuration: download)),
        onProgress: { onDownload?($0.relativePath) })
    } catch {
      throw SpeechModelProblem(error)
    }
    return try Captioner(
      transcriber: transcriber, language: language, cut: cut, idleSilence: idleSilence,
      onError: onError, onEvent: onEvent)
  }

  private init(
    transcriber: Transcriber,
    language: SpokenLanguage,
    cut: CaptionCut,
    idleSilence: Bool,
    onError: @escaping @Sendable (String) -> Void,
    onEvent: @escaping @Sendable (CaptionEvent) -> Void
  ) throws {
    self.transcriber = transcriber
    self.language = language
    // The break rules are English ones, so another language keeps the engine's lines.
    splitter = cut == .pieces && language == .english ? LineSplitter() : nil
    self.idleSilence = idleSilence
    self.onError = onError
    self.onEvent = onEvent
    stream = try transcriber.createStream(updateInterval: 0.5)
    stream.addListener { [unowned self] event in handle(event) }
    try stream.start()
    if idleSilence {
      let timer = DispatchSource.makeTimerSource(queue: queue)
      timer.schedule(deadline: .now() + 0.1, repeating: 0.1)
      timer.setEventHandler { [weak self] in self?.fillGap() }
      timer.resume()
      self.timer = timer
    }
  }

  /// The most audio that has been waiting for the model at once, in seconds.
  public var worstBacklog: Double { lock.withLock { worstWaiting } }

  /// Queues audio and returns at once.
  public func accept(_ chunk: AudioChunk) {
    guard !chunk.samples.isEmpty else { return }
    lock.withLock {
      lastArrival = HostClock.now()
      waiting += chunk.duration
      worstWaiting = max(worstWaiting, waiting)
    }
    queue.async { [self] in
      lock.withLock { waiting -= chunk.duration }
      silenceFed = 0
      sampleRate = chunk.sampleRate
      feed(chunk)
    }
  }

  /// Transcribes what is queued, completes the open line and stops. Blocks until done.
  public func finish() {
    queue.sync {
      guard !finished else { return }
      finished = true
      timer?.cancel()
      timer = nil
      do { try stream.stop() } catch { onError("\(error)") }
    }
  }

  private func feed(_ chunk: AudioChunk) {
    guard !finished else { return }
    timeline.append(duration: chunk.duration, capturedAt: chunk.time)
    do {
      try stream.addAudio(chunk.samples, sampleRate: Int32(chunk.sampleRate))
    } catch {
      onError("\(error)")
    }
  }

  /// The model only ends a line when it hears silence, so supply some if the audio stops.
  private func fillGap() {
    let (arrival, queued) = lock.withLock { (lastArrival, waiting) }
    let now = HostClock.now()
    guard let arrival, queued < 0.001, now - arrival > 0.5 else { return }
    // Always a second, so that audio not yet looked at gets a pass; longer if a line is open.
    guard silenceFed < 1 || (!openLines.isEmpty && silenceFed < 4) else { return }
    silenceFed += 0.1
    feed(
      AudioChunk(
        samples: [Float](repeating: 0, count: sampleRate / 10),
        sampleRate: sampleRate,
        time: now - 0.1))
  }

  private func handle(_ event: TranscriptEvent) {
    if let failure = event as? TranscriptError {
      onError("\(failure.error)")
      return
    }
    let line = event.line
    let final = event is LineCompleted
    // A pass can report a completed line as changed too; only completion speaks for it.
    guard final || (event is LineTextChanged && !line.isComplete) else { return }
    guard !doneLines.contains(line.lineId) else { return }
    let text = language.tidied(line.text)
    if final {
      doneLines.insert(line.lineId)
      let wasOpen = openLines.remove(line.lineId) != nil
      if text.isEmpty && !wasOpen { return }
    } else {
      if text.isEmpty { return }
      openLines.insert(line.lineId)
    }
    let from = Double(line.startTime)
    let to = min(from + Double(line.duration), timeline.length)
    guard let origin = timeline.origin, let start = timeline.startTime(at: from),
      let end = timeline.endTime(at: to)
    else { return }
    let said = CaptionEvent(
      line: line.lineId, text: text, isFinal: final,
      start: start - origin, end: end - origin, lag: HostClock.now() - end)
    for event in splitter?.split(said) ?? [said] { onEvent(event) }
  }
}
