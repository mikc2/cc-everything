import CaptionKit
import Foundation

// Speech and translation for the desktop app. Captions go to stdout as JSON lines. Stdin is the
// app's hold on this process: when it closes, however the app ended, this stops.

private let writer = MessageWriter(.standardOutput)

private func note(_ message: String) {
  FileHandle.standardError.write(Data("cc-helper: \(message)\n".utf8))
}

private enum Stop {
  case sourceFinished
  /// The app went away, or something signalled this process.
  case told
}

/// Ends the run when the app goes away. Before any audio has started there is nothing to tear
/// down, so it exits there and then; after that it asks for a clean stop and will not wait long.
private final class Lifeline: @unchecked Sendable {
  private let lock = NSLock()
  private var listening = false
  private var cut = false
  private let end: AsyncStream<Stop>.Continuation
  private var watches: [any DispatchSourceProtocol] = []

  init(_ end: AsyncStream<Stop>.Continuation) {
    self.end = end
  }

  func hold() {
    Thread.detachNewThread { [self] in
      var buffer = [UInt8](repeating: 0, count: 256)
      while true {
        let count = read(STDIN_FILENO, &buffer, buffer.count)
        if count == 0 || (count < 0 && errno != EINTR) { break }
      }
      pull()
    }
    // A second hold, in case some other process still has the pipe open.
    let parent = DispatchSource.makeProcessSource(
      identifier: getppid(), eventMask: .exit, queue: .global())
    parent.setEventHandler { [self] in pull() }
    parent.resume()
    watches.append(parent)
    for number in [SIGINT, SIGTERM, SIGHUP] {
      signal(number, SIG_IGN)
      let handler = DispatchSource.makeSignalSource(signal: number, queue: .global())
      handler.setEventHandler { [self] in pull() }
      handler.resume()
      watches.append(handler)
    }
  }

  /// Call just before starting audio. False if it is already too late.
  func beginListening() -> Bool {
    lock.withLock {
      listening = true
      return !cut
    }
  }

  private func pull() {
    let (first, running) = lock.withLock {
      defer { cut = true }
      return (!cut, listening)
    }
    guard first else { return }
    guard running else { _exit(0) }
    end.yield(.told)
    DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
      note("did not stop in time")
      _exit(1)
    }
  }
}

private final class Hearing: @unchecked Sendable {
  private let lock = NSLock()
  private var watch: HearingWatch

  init(startedAt: Double) {
    watch = HearingWatch(startedAt: startedAt)
  }

  func heard(_ chunk: AudioChunk) {
    lock.withLock { watch.record(chunk, now: HostClock.now()) }
  }

  func report() {
    let news = lock.withLock { watch.news(now: HostClock.now()) }
    if let news { writer.send(.audio(news)) }
  }
}

private final class Once: @unchecked Sendable {
  private let lock = NSLock()
  private var done = false

  func run(_ body: () -> Void) {
    let first = lock.withLock {
      defer { done = true }
      return !done
    }
    if first { body() }
  }
}

@main
enum Helper {
  static func main() async {
    // Writing to an app that has gone must be an error, not a sudden death with the tap open.
    signal(SIGPIPE, SIG_IGN)
    do {
      try await run(HelperOptions(Array(CommandLine.arguments.dropFirst())))
    } catch let problem as HelperOptions.Problem {
      note("\(problem)\n\(HelperOptions.usage)")
      exit(64)
    } catch let problem as SpeechModelProblem {
      note("\(problem.underlying)")
      writer.send(.error(code: problem.code, message: problem.description))
      exit(1)
    } catch {
      note("\(error)")
      // Not one of ours to translate, so the app shows it as it is.
      writer.send(.error(code: nil, message: "\(error)"))
      exit(1)
    }
  }

  private static func run(_ options: HelperOptions) async throws {
    let (ended, end) = AsyncStream.makeStream(of: Stop.self)
    let lifeline = Lifeline(end)
    lifeline.hold()

    let source: any AudioSource =
      switch options.input {
      case .file(let path): try WavFileSource(path: path)
      case .systemAudio: SystemAudioTap(onWarning: { note($0) })
      }

    writer.send(.status(.loading))
    let translator = options.translateTo.map { target in
      LineTranslator(
        load: { try await AppleTranslator.load(from: options.language, to: target) },
        onState: { writer.send(.translator($0)) },
        onTranslation: { writer.send(.translation(line: $0, text: $1)) })
    }
    // Not waited for: captions must not be held up by the translator.
    Task { await translator?.start() }

    let downloading = Once()
    let captioner = try await Captioner.load(
      model: options.model,
      language: options.language,
      cut: options.cut,
      onDownload: { _ in downloading.run { writer.send(.status(.downloading)) } },
      onError: {
        note("transcription error: \($0)")
        writer.send(.error(code: .speechFailing, message: "Speech recognition keeps failing."))
      },
      onEvent: {
        // The line goes out before it is handed on, so its translation cannot overtake it.
        writer.send(.caption(line: $0.line, text: $0.text, isFinal: $0.isFinal, lag: $0.lag))
        if let translator {
          translator.submit($0)
        } else if $0.isFinal {
          // Every final line gets a translation message, an empty one if there is none to give.
          writer.send(.translation(line: $0.line, text: ""))
        }
      })

    guard lifeline.beginListening() else { return }
    let hearing = Hearing(startedAt: HostClock.now())
    try source.start(
      onChunk: { chunk in
        hearing.heard(chunk)
        captioner.accept(chunk)
      },
      onFinish: { end.yield(.sourceFinished) })
    writer.send(.status(.listening))

    let ticker = DispatchSource.makeTimerSource(queue: .global())
    ticker.schedule(deadline: .now() + 0.5, repeating: 0.5)
    ticker.setEventHandler { hearing.report() }
    ticker.resume()

    let stop = await ended.first { _ in true }
    ticker.cancel()
    source.stop()
    captioner.finish()
    await translator?.finish()
    hearing.report()
    // Told to stop, it says nothing: only the app knows whether it asked.
    if stop == .sourceFinished { writer.send(.status(.ended)) }
  }
}
