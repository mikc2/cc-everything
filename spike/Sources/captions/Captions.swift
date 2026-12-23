import CaptionKit
import Foundation

private func note(_ message: String) {
  FileHandle.standardError.write(Data((message + "\n").utf8))
}

/// What happened during the run, gathered from the source and model threads.
private final class Report: @unchecked Sendable {
  private let lock = NSLock()
  private var monitor: SignalMonitor
  private var reported = SignalMonitor.State.starting
  private var partialLags: [Double] = []
  private var finalLags: [Double] = []
  private var firstText: [UInt64: Double] = [:]

  init(startedAt: Double) {
    monitor = SignalMonitor(startedAt: startedAt)
  }

  func heard(_ chunk: AudioChunk) {
    lock.withLock { monitor.record(chunk, now: HostClock.now()) }
  }

  func show(_ event: CaptionEvent) {
    lock.withLock {
      if event.isFinal {
        finalLags.append(event.lag)
      } else {
        partialLags.append(event.lag)
        if firstText[event.line] == nil {
          firstText[event.line] = event.end + event.lag - event.start
        }
      }
    }
    print(
      String(
        format: "[%7.2f-%7.2f] %@ lag %5.2fs  %@", event.start, event.end,
        event.isFinal ? "FINAL " : "  ... ", event.lag, event.text))
    fflush(stdout)
  }

  /// Warns when the kind of silence changes, and prints the level every other second.
  func watchSignal(tick: Int) {
    let (state, peak, changed) = lock.withLock {
      let state = monitor.state(now: HostClock.now())
      let changed = state != reported
      reported = state
      return (state, tick % 2 == 0 ? monitor.takeWindowPeak() : nil, changed)
    }
    if changed {
      switch state {
      case .zeros:
        note(
          "WARNING: audio is exactly zero. If something is playing, capture is blocked "
            + "or not permitted.")
      case .noCallbacks:
        note("WARNING: no audio callbacks at all. Nothing is arriving from the tap.")
      case .sound:
        note("audio is arriving")
      case .starting:
        break
      }
    }
    if let peak {
      note(String(format: "signal: %@ peak %.4f", "\(state)", peak))
    }
  }

  func summary(backlog: Double) {
    lock.withLock {
      func line(_ name: String, _ values: [Double]) {
        guard let lag = LagSummary(values) else { return note("\(name): none") }
        note(
          String(
            format: "%@: n=%d median %.2fs p90 %.2fs max %.2fs", name, lag.count,
            lag.median, lag.p90, lag.max))
      }
      line("lag, partial text", partialLags)
      line("lag, final line", finalLags)
      line("line start to first text", Array(firstText.values))
      note(String(format: "worst audio backlog: %.2fs", backlog))
      note(
        String(
          format: "audio chunks: %d, with sound: %d, peak %.4f", monitor.chunks,
          monitor.soundChunks, monitor.peak))
      if monitor.chunks == 0 {
        note("WARNING: no audio callbacks at all during this run.")
      } else if monitor.soundChunks == 0 {
        note("WARNING: every sample in this run was exactly zero.")
      }
    }
  }
}

@main
enum Captions {
  static func main() async {
    do {
      try await run(Options(Array(CommandLine.arguments.dropFirst())))
    } catch let problem as Options.Problem {
      note("\(problem)\n\(Options.usage)")
      exit(64)
    } catch {
      note("\(error)")
      exit(1)
    }
  }

  private static func run(_ options: Options) async throws {
    let source: any AudioSource =
      if let file = options.file { try WavFileSource(path: file) } else {
        SystemAudioTap(onWarning: { note("WARNING: \($0)") })
      }

    // Signals end the run the same way as running out of time, so the tap is torn down.
    let (ended, end) = AsyncStream.makeStream(of: Void.self)
    let signals = [SIGINT, SIGTERM, SIGHUP].map { number in
      signal(number, SIG_IGN)
      let handler = DispatchSource.makeSignalSource(signal: number, queue: .global())
      handler.setEventHandler {
        // A second one gives up on a clean exit, for example during a model download.
        signal(number, SIG_DFL)
        end.yield()
      }
      handler.resume()
      return handler
    }
    defer {
      for handler in signals { handler.cancel() }
    }

    // run-app.sh reads this to know which process to stop.
    note("pid \(getpid())")
    note("loading the \(options.model.rawValue) model (downloaded on first use)")
    let box = ReportBox()
    let captioner = try await Captioner.load(
      model: options.model,
      onDownload: { box.downloading($0) },
      onError: { note("transcription error: \($0)") },
      onEvent: { box.report?.show($0) })

    let report = Report(startedAt: HostClock.now())
    box.report = report
    try source.start(
      onChunk: { chunk in
        report.heard(chunk)
        captioner.accept(chunk)
      },
      onFinish: { end.yield() })
    note("listening to \(options.file == nil ? "system audio" : "the file"); Ctrl-C to stop")

    let ticker = DispatchSource.makeTimerSource(queue: .global())
    if options.file == nil {
      let ticks = Counter()
      ticker.schedule(deadline: .now() + 1, repeating: 1)
      ticker.setEventHandler { report.watchSignal(tick: ticks.next()) }
    }
    ticker.resume()
    if let seconds = options.seconds {
      DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { end.yield() }
    }

    for await _ in ended { break }
    ticker.cancel()
    source.stop()
    captioner.finish()
    report.summary(backlog: captioner.worstBacklog)
  }
}

/// The report starts with the audio, after the model that feeds it has loaded.
private final class ReportBox: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: Report?
  private var file = ""

  var report: Report? {
    get { lock.withLock { stored } }
    set { lock.withLock { stored = newValue } }
  }

  func downloading(_ path: String) {
    let isNew = lock.withLock {
      defer { file = path }
      return file != path
    }
    if isNew { note("downloading \(path)") }
  }
}

private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var value = 0

  func next() -> Int {
    lock.withLock {
      value += 1
      return value
    }
  }
}
