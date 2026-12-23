import CoreAudio
import Foundation

public struct TapError: Error, CustomStringConvertible {
  public let step: String
  public let status: OSStatus

  public var description: String {
    let bytes = withUnsafeBytes(of: status.bigEndian) { Array($0) }
    let code =
      bytes.allSatisfy { (32..<127).contains($0) }
      ? " '\(String(decoding: bytes, as: UTF8.self))'" : ""
    return "system audio tap: \(step) failed with status \(status)\(code)"
  }
}

/// Everything the Mac is playing, as mono chunks. The playing audio is not muted or changed.
///
/// A refused capture permission is not an error here: the chunks are all zeros.
public final class SystemAudioTap: AudioSource, @unchecked Sendable {
  var tapID = AudioObjectID(kAudioObjectUnknown)
  private var deviceID = AudioObjectID(kAudioObjectUnknown)
  private var procID: AudioDeviceIOProcID?
  private var signal: DispatchSourceUserDataAdd?
  private let delivery = DispatchQueue(label: "captions.tap", qos: .userInitiated)
  private let lock = NSLock()

  private let onWarning: @Sendable (String) -> Void

  /// `onWarning` hears about audio that was captured but thrown away.
  public init(onWarning: @escaping @Sendable (String) -> Void = { _ in }) {
    self.onWarning = onWarning
  }

  deinit { stop() }

  public func start(
    onChunk: @escaping @Sendable (AudioChunk) -> Void,
    onFinish: @escaping @Sendable () -> Void
  ) throws {
    lock.lock()
    defer { lock.unlock() }
    // Outside the `do`: the cleanup below must not tear down the tap already running.
    guard tapID == kAudioObjectUnknown, deviceID == kAudioObjectUnknown else {
      throw TapError(step: "start a tap that is already running", status: kAudio_ParamError)
    }
    do {
      try open(onChunk: onChunk)
    } catch {
      close()
      throw error
    }
  }

  public func stop() {
    lock.lock()
    defer { lock.unlock() }
    close()
  }

  private func open(onChunk: @escaping @Sendable (AudioChunk) -> Void) throws {
    let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
    description.uuid = UUID()
    description.name = "captions"
    description.isPrivate = true
    description.muteBehavior = .unmuted
    try check("create tap", AudioHardwareCreateProcessTap(description, &tapID))

    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioTapPropertyFormat,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    try check(
      "read tap format",
      AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format))
    guard format.mFormatID == kAudioFormatLinearPCM,
      format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32
    else {
      throw TapError(step: "expect 32-bit float audio", status: kAudio_ParamError)
    }
    let sampleRate = Int(format.mSampleRate)

    let aggregate: [String: Any] = [
      kAudioAggregateDeviceNameKey: "captions",
      kAudioAggregateDeviceUIDKey: UUID().uuidString,
      kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceTapListKey: [
        [
          kAudioSubTapUIDKey: description.uuid.uuidString,
          kAudioSubTapDriftCompensationKey: true,
        ]
      ],
    ]
    try check(
      "create aggregate device",
      AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID))

    let ring = SampleRing()
    let signal = DispatchSource.makeUserDataAddSource(queue: delivery)
    let warn = onWarning
    var losses = LossReport()
    signal.setEventHandler {
      if let warning = losses.warning(
        dropped: ring.dropped, truncated: ring.truncated, now: HostClock.now())
      {
        warn(warning)
      }
      while let next = ring.pop() {
        onChunk(
          AudioChunk(
            samples: next.samples,
            sampleRate: sampleRate,
            time: Double(AudioConvertHostTimeToNanos(next.hostTime)) / 1_000_000_000))
      }
    }
    signal.resume()
    self.signal = signal

    // A nil queue runs the block on the IO thread itself: copy and get out.
    try check(
      "create IO proc",
      AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, nil) {
        _, input, inputTime, _, _ in
        ring.push(input, hostTime: inputTime.pointee.mHostTime)
        signal.add(data: 1)
      })
    try check("start device", AudioDeviceStart(deviceID, procID))
  }

  private func close() {
    if deviceID != kAudioObjectUnknown {
      if let procID {
        AudioDeviceStop(deviceID, procID)
        AudioDeviceDestroyIOProcID(deviceID, procID)
      }
      AudioHardwareDestroyAggregateDevice(deviceID)
    }
    if tapID != kAudioObjectUnknown {
      AudioHardwareDestroyProcessTap(tapID)
    }
    procID = nil
    deviceID = AudioObjectID(kAudioObjectUnknown)
    tapID = AudioObjectID(kAudioObjectUnknown)
    signal?.cancel()
    signal = nil
  }

  private func check(_ step: String, _ status: OSStatus) throws {
    if status != noErr { throw TapError(step: step, status: status) }
  }
}
