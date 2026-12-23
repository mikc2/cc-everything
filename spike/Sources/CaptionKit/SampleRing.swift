import CoreAudio
import os

/// Hands mono audio from the Core Audio IO thread to a consumer without allocating on the producer.
/// One producer, one consumer.
final class SampleRing: @unchecked Sendable {
  private let slots: Int
  private let slotFrames: Int
  private let storage: UnsafeMutablePointer<Float>
  private let counts: UnsafeMutablePointer<Int>
  private let times: UnsafeMutablePointer<UInt64>
  private let state = OSAllocatedUnfairLock(initialState: State())

  private struct State {
    var written = 0
    var read = 0
    var dropped = 0
    var truncated = 0
  }

  init(slots: Int = 512, slotFrames: Int = 8192) {
    self.slots = slots
    self.slotFrames = slotFrames
    storage = .allocate(capacity: slots * slotFrames)
    counts = .allocate(capacity: slots)
    times = .allocate(capacity: slots)
  }

  deinit {
    storage.deallocate()
    counts.deallocate()
    times.deallocate()
  }

  /// Buffers thrown away because the consumer fell behind.
  var dropped: Int { state.withLock { $0.dropped } }
  /// Buffers that were longer than a slot and lost their end.
  var truncated: Int { state.withLock { $0.truncated } }

  /// Producer: mixes every channel of `list` down to mono into the next free slot.
  func push(_ list: UnsafePointer<AudioBufferList>, hostTime: UInt64) {
    let (index, full) = state.withLock { ($0.written % slots, $0.written - $0.read >= slots) }
    if full {
      state.withLock { $0.dropped += 1 }
      return
    }
    let (frames, cut) = Downmix.mono(
      list, into: storage + index * slotFrames, capacity: slotFrames)
    if cut { state.withLock { $0.truncated += 1 } }
    if frames == 0 { return }
    counts[index] = frames
    times[index] = hostTime
    state.withLock { $0.written += 1 }
  }

  /// Consumer: the oldest waiting slot, or nil.
  func pop() -> (samples: [Float], hostTime: UInt64)? {
    let index: Int? = state.withLock { $0.read < $0.written ? $0.read % slots : nil }
    guard let index else { return nil }
    let samples = Array(
      UnsafeBufferPointer(start: storage + index * slotFrames, count: counts[index]))
    let hostTime = times[index]
    state.withLock { $0.read += 1 }
    return (samples, hostTime)
  }
}

/// Turns the ring's loss counts into a warning, at most once a second.
struct LossReport {
  private var told = (dropped: 0, truncated: 0)
  private var toldAt = -Double.infinity

  mutating func warning(dropped: Int, truncated: Int, now: Double) -> String? {
    guard (dropped, truncated) != told, now - toldAt >= 1 else { return nil }
    told = (dropped, truncated)
    toldAt = now
    return "audio lost: \(dropped) buffers dropped, \(truncated) cut short (since capture began)"
  }
}

enum Downmix {
  /// Averages all channels of 32-bit float audio, interleaved or one buffer per channel.
  /// Returns the number of frames written, and whether any were left out for lack of room.
  static func mono(
    _ list: UnsafePointer<AudioBufferList>, into out: UnsafeMutablePointer<Float>, capacity: Int
  ) -> (frames: Int, truncated: Bool) {
    let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
    var frames = capacity
    var channels = 0
    var truncated = false
    for buffer in buffers where buffer.mData != nil && buffer.mNumberChannels > 0 {
      let width = Int(buffer.mNumberChannels)
      let available = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * width)
      truncated = truncated || available > capacity
      frames = min(frames, available)
      channels += width
    }
    if channels == 0 { return (0, false) }
    out.update(repeating: 0, count: frames)
    for buffer in buffers where buffer.mData != nil && buffer.mNumberChannels > 0 {
      let width = Int(buffer.mNumberChannels)
      let data = buffer.mData!.assumingMemoryBound(to: Float.self)
      for channel in 0..<width {
        for frame in 0..<frames {
          out[frame] += data[frame * width + channel] / Float(channels)
        }
      }
    }
    return (frames, truncated)
  }
}
