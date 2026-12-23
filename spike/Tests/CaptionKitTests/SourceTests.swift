import CoreAudio
import Foundation
import Testing

@testable import CaptionKit

@Test func downmixAveragesInterleavedChannels() {
  var input: [Float] = [1, 0, 0.5, 0.5, -1, 1]
  var output = [Float](repeating: 9, count: 8)
  let frames = input.withUnsafeMutableBytes { bytes in
    var list = AudioBufferList(
      mNumberBuffers: 1,
      mBuffers: AudioBuffer(
        mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
    return output.withUnsafeMutableBufferPointer {
      Downmix.mono(&list, into: $0.baseAddress!, capacity: $0.count).frames
    }
  }
  #expect(frames == 3)
  #expect(Array(output.prefix(3)) == [0.5, 0.5, 0])
}

@Test func downmixAveragesOneBufferPerChannel() {
  var left: [Float] = [1, 0.5]
  var right: [Float] = [0, 0.5]
  var output = [Float](repeating: 9, count: 2)
  let list = AudioBufferList.allocate(maximumBuffers: 2)
  defer { free(list.unsafeMutablePointer) }
  left.withUnsafeMutableBytes { leftBytes in
    right.withUnsafeMutableBytes { rightBytes in
      list[0] = AudioBuffer(
        mNumberChannels: 1, mDataByteSize: 8, mData: leftBytes.baseAddress)
      list[1] = AudioBuffer(
        mNumberChannels: 1, mDataByteSize: 8, mData: rightBytes.baseAddress)
      output.withUnsafeMutableBufferPointer {
        _ = Downmix.mono(list.unsafePointer, into: $0.baseAddress!, capacity: 2)
      }
    }
  }
  #expect(output == [0.5, 0.5])
}

@Test func ringKeepsOrderAndCountsWhatItDrops() {
  let ring = SampleRing(slots: 2, slotFrames: 4)
  var samples: [Float] = [0.25, 0.75]
  samples.withUnsafeMutableBytes { bytes in
    var list = AudioBufferList(
      mNumberBuffers: 1,
      mBuffers: AudioBuffer(
        mNumberChannels: 1, mDataByteSize: 8, mData: bytes.baseAddress))
    for time in 1...3 { ring.push(&list, hostTime: UInt64(time)) }
  }
  #expect(ring.dropped == 1)
  #expect(ring.pop()?.hostTime == 1)
  #expect(ring.pop()?.samples == [0.25, 0.75])
  #expect(ring.pop() == nil)
}

@Test func ringCountsBuffersItHasToCut() {
  let ring = SampleRing(slots: 4, slotFrames: 2)
  var samples: [Float] = [0.1, 0.2, 0.3]
  samples.withUnsafeMutableBytes { bytes in
    var list = AudioBufferList(
      mNumberBuffers: 1,
      mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 12, mData: bytes.baseAddress))
    ring.push(&list, hostTime: 1)
  }
  #expect(ring.truncated == 1)
  #expect(ring.pop()?.samples == [0.1, 0.2])
}

@Test func lossesAreReportedOnceASecondAtMost() {
  var report = LossReport()
  #expect(report.warning(dropped: 0, truncated: 0, now: 0) == nil)
  #expect(report.warning(dropped: 1, truncated: 0, now: 1)?.contains("1 buffers dropped") == true)
  #expect(report.warning(dropped: 2, truncated: 0, now: 1.5) == nil)
  #expect(report.warning(dropped: 2, truncated: 0, now: 2.5) != nil)
  #expect(report.warning(dropped: 2, truncated: 0, now: 9) == nil)
}

@Test func aSecondStartIsRefusedAndLeavesTheFirstAlone() {
  // No real tap: that would need permission. An object id stands for one already running.
  let tap = SystemAudioTap()
  tap.tapID = 4_000_000
  #expect(throws: TapError.self) { try tap.start(onChunk: { _ in }, onFinish: {}) }
  #expect(tap.tapID == 4_000_000)
  tap.tapID = 0
}

private final class Collected: @unchecked Sendable {
  private let lock = NSLock()
  private var chunks: [(chunk: AudioChunk, arrived: Double)] = []
  func add(_ chunk: AudioChunk) { lock.withLock { chunks.append((chunk, HostClock.now())) } }
  var all: [(chunk: AudioChunk, arrived: Double)] { lock.withLock { chunks } }
}

/// A silent 16 kHz mono 16-bit WAV file.
private func silentWav(seconds: Double) throws -> URL {
  let bytes = Int(seconds * 16_000) * 2
  var data = Data()
  func put<T: FixedWidthInteger>(_ value: T) {
    withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
  }
  data.append(contentsOf: Array("RIFF".utf8))
  put(UInt32(36 + bytes))
  data.append(contentsOf: Array("WAVEfmt ".utf8))
  put(UInt32(16))
  put(UInt16(1))
  put(UInt16(1))
  put(UInt32(16_000))
  put(UInt32(32_000))
  put(UInt16(2))
  put(UInt16(16))
  data.append(contentsOf: Array("data".utf8))
  put(UInt32(bytes))
  data.append(Data(count: bytes))
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("captions-\(UUID().uuidString).wav")
  try data.write(to: url)
  return url
}

@Test func wavSourcePlaysAtRealTimeThenFinishes() async throws {
  let url = try silentWav(seconds: 0.45)
  defer { try? FileManager.default.removeItem(at: url) }
  let source = try WavFileSource(path: url.path, chunkSeconds: 0.1)
  let collected = Collected()
  let began = HostClock.now()
  await withCheckedContinuation { done in
    do {
      try source.start(onChunk: { collected.add($0) }, onFinish: { done.resume() })
    } catch {
      Issue.record(error)
      done.resume()
    }
  }
  let chunks = collected.all
  #expect(chunks.map(\.chunk.samples.count) == [1600, 1600, 1600, 1600, 800])
  #expect(HostClock.now() - began >= 0.45)
  // Nothing arrives before its last sample would have played.
  for entry in chunks {
    #expect(entry.arrived >= entry.chunk.time + entry.chunk.duration - 0.001)
  }
}

@Test func wavSourceStopsWhenTold() async throws {
  let url = try silentWav(seconds: 2)
  defer { try? FileManager.default.removeItem(at: url) }
  let source = try WavFileSource(path: url.path, chunkSeconds: 0.1)
  let collected = Collected()
  try source.start(onChunk: { collected.add($0) }, onFinish: { Issue.record("finished") })
  try await Task.sleep(for: .seconds(0.35))
  source.stop()
  source.stop()
  let count = collected.all.count
  try await Task.sleep(for: .seconds(0.4))
  #expect(collected.all.count <= count + 1)
  #expect(count < 8)
}
