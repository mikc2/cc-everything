import Foundation
import Testing

/// The shell scripts run here against stand-ins for `say`, `afplay`, `open` and the app, so no
/// audio is played or captured.
private struct Sandbox {
  let root: URL
  let bin: URL

  init(_ script: String) throws {
    let files = FileManager.default
    root = files.temporaryDirectory.appendingPathComponent("captions-\(UUID().uuidString)")
    bin = root.appendingPathComponent("bin")
    try files.createDirectory(at: bin, withIntermediateDirectories: true)
    try files.createDirectory(
      at: root.appendingPathComponent(".build/CaptionSpike.app"), withIntermediateDirectories: true)
    let spike = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    try files.copyItem(
      at: spike.appendingPathComponent(script), to: root.appendingPathComponent(script))
  }

  func add(_ path: String, _ body: String) throws {
    let url = root.appendingPathComponent(path)
    try "#!/bin/sh\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
  }

  func write(_ name: String, _ text: String) throws {
    try (text + "\n").write(
      to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
  }

  func exists(_ name: String) -> Bool {
    FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path)
  }

  func start(_ script: String, input: String = "") throws -> Process {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = [root.appendingPathComponent(script).path]
    process.environment = [
      "PATH": "\(bin.path):/usr/bin:/bin", "BOX": root.path, "TMPDIR": root.path,
    ]
    let stdin = Pipe()
    process.standardInput = stdin
    // A file, so that a process left behind cannot hold the test open.
    let log = root.appendingPathComponent("output")
    FileManager.default.createFile(atPath: log.path, contents: nil)
    process.standardOutput = try FileHandle(forWritingTo: log)
    process.standardError = process.standardOutput
    try process.run()
    try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
    try stdin.fileHandleForWriting.close()
    return process
  }

  var output: String {
    (try? String(contentsOf: root.appendingPathComponent("output"), encoding: .utf8)) ?? ""
  }

  func remove() { try? FileManager.default.removeItem(at: root) }
}

private let zero = "signal: zeros peak 0.0000"
private let loud = "signal: sound peak 0.5000"
private let clip = "[ 1.00- 4.00] FINAL  lag 0.50s  The quick brown fox jumps over the lazy dog."
private let dialogue = "[ 9.00-12.00] FINAL  lag 0.50s  We should leave before dark."

private func netflixCheck(
  baseline: String = zero, control: String = "\(loud)\n\(clip)",
  netflix: String = "\(loud)\n\(dialogue)", input: String = "\n\n\ny\n", afplayFails: Bool = false
) throws -> (output: String, stopped: Bool) {
  let box = try Sandbox("netflix-check.sh")
  defer { box.remove() }
  try box.write("baseline", baseline)
  try box.write("control", control)
  try box.write("netflix", netflix)
  try box.write("feed", "listening to system audio")
  try box.add("bin/say", "exit 0")
  try box.add(
    "bin/afplay", afplayFails ? "exit 1" : "cat \"$BOX/control\" >>\"$BOX/feed\"; /bin/sleep 0.4")
  try box.add(
    "bin/sleep",
    """
    case $1 in
    8) cat "$BOX/baseline" >>"$BOX/feed" ;;
    30) cat "$BOX/netflix" >>"$BOX/feed" ;;
    esac
    /bin/sleep 0.4
    """)
  try box.add(
    "run-app.sh",
    """
    tail -f "$BOX/feed" &
    follower=$!
    trap 'kill $follower; : >"$BOX/stopped"; exit 0' TERM
    wait $follower
    """)
  let process = try box.start("netflix-check.sh", input: input)
  process.waitUntilExit()
  return (box.output, box.exists("stopped"))
}

@Suite(.serialized) struct ScriptTests {
  @Test func netflixIsConfirmedOnlyWhenTheUserSaysTheCaptionsMatch() throws {
    let yes = try netflixCheck()
    #expect(yes.output.contains("RESULT: CONFIRMED"), "\(yes.output)")
    #expect(yes.stopped)
    let no = try netflixCheck(input: "\n\n\nn\n")
    #expect(no.output.contains("RESULT: not confirmed"), "\(no.output)")
    #expect(!no.output.contains("CONFIRMED"))
  }

  @Test func otherSoundInTheBaselineIsInconclusive() throws {
    let run = try netflixCheck(baseline: loud)
    #expect(run.output.contains("baseline was not silent"), "\(run.output)")
  }

  @Test func noiseWithoutTheControlWordsIsInconclusive() throws {
    let run = try netflixCheck(control: loud)
    #expect(run.output.contains("control clip was not captioned"), "\(run.output)")
  }

  @Test func zerosDuringNetflixLookBlocked() throws {
    let run = try netflixCheck(netflix: zero)
    #expect(run.output.contains("looks blocked"), "\(run.output)")
  }

  @Test func soundWithoutCaptionsIsNotConfirmed() throws {
    let run = try netflixCheck(netflix: loud)
    #expect(run.output.contains("no captions"), "\(run.output)")
  }

  @Test func theAppIsStoppedOnEndOfInputAndOnAFailedCommand() throws {
    #expect(try netflixCheck(input: "\n").stopped)
    #expect(try netflixCheck(afplayFails: true).stopped)
  }

  /// A signal sent before the app exists still reaches it, and nothing else is signalled.
  @Test(arguments: [false, true])
  func runAppStopsOnlyTheAppItStarted(wholeGroup: Bool) throws {
    let box = try Sandbox("run-app.sh")
    defer { box.remove() }
    // As with the real `open`, the app is a separate process that outlives it. It names itself
    // late, then waits to be interrupted.
    try box.add(
      "bin/open",
      """
      while [ "$1" != --stderr ]; do shift; done
      exec /usr/bin/perl -MPOSIX -e '
        my $app = fork;
        if ($app) { open(F, ">", "$ENV{BOX}/launched"); waitpid $app, 0; exit 0 }
        POSIX::setsid();
        $SIG{INT} = sub { open(F, ">", "$ENV{BOX}/interrupted"); exit 0 };
        open(E, ">>", $ARGV[0]);
        sleep 1;
        syswrite(E, "pid $$\\n");
        sleep 20;
      ' "$2"
      """)
    let decoy = Process()
    decoy.executableURL = URL(fileURLWithPath: "/bin/sleep")
    decoy.arguments = ["30"]
    try decoy.run()
    defer { decoy.terminate() }

    let process = try box.start("run-app.sh")
    // `open` has been called, but the app has not yet said who it is.
    let deadline = Date().addingTimeInterval(10)
    while !box.exists("launched"), Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
    if wholeGroup {
      process.terminate()
    } else {
      kill(process.processIdentifier, SIGTERM)
    }
    process.waitUntilExit()
    let written = Date().addingTimeInterval(5)
    while !box.exists("interrupted"), Date() < written { Thread.sleep(forTimeInterval: 0.05) }
    #expect(box.exists("interrupted"), "\(box.output)")
    #expect(decoy.isRunning)
  }
}
