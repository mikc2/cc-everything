---------------------------- MODULE CaptureHandoff ----------------------------
(* Captured audio moving from the Core Audio IO thread to the delivery queue. *)
(* Code: spike/Sources/CaptionKit/SampleRing.swift and SystemAudioTap.swift.  *)
(* Each action is one locked block, or one stretch of unlocked code.          *)
EXTENDS Naturals, Sequences

CONSTANTS Slots, Buffers,
          \* TRUE/TRUE/TRUE/TRUE is the code as written; FALSE breaks it on purpose.
          FullCheck,          \* push() refuses a full ring
          PublishAfterWrite,  \* push() raises `written` only after filling the slot
          ReleaseAfterCopy,   \* pop() raises `read` only after copying the slot
          SignalAfterPush     \* the IO block calls signal.add

Torn == 99                                \* a half-written slot

VARIABLES
  slot, meta,               \* storage, and counts/times, per slot
  written, read, dropped,   \* SampleRing.State
  ppc, cur, idx,            \* IO thread: program point, buffer number, slot
  hpc, hidx, got,           \* delivery handler: program point, slot, copy
  pending,                  \* signal.add not yet taken by the handler
  delivered,                \* buffers given to onChunk, in order
  droppedIds, warned,       \* lost buffers; the drop count last passed to onWarning
  stop,                     \* "running", "deviceStopped", "returned"
  late                      \* onChunk ran after stop() returned

vars == <<slot, meta, written, read, dropped, ppc, cur, idx, hpc, hidx, got,
          pending, delivered, droppedIds, warned, stop, late>>

Ix == 0 .. (Slots - 1)

Init ==
  /\ slot = [i \in Ix |-> 0] /\ meta = [i \in Ix |-> 0]
  /\ written = 0 /\ read = 0 /\ dropped = 0
  /\ ppc = "idle" /\ cur = 0 /\ idx = 0
  /\ hpc = "idle" /\ hidx = 0 /\ got = <<0, 0>>
  /\ pending = FALSE /\ delivered = <<>>
  /\ droppedIds = {} /\ warned = 0
  /\ stop = "running" /\ late = FALSE

(* ---------------- producer: SampleRing.push, then signal.add ------------- *)
\* Assumption: AudioDeviceStop lets no new callback begin.
Arrive ==
  /\ ppc = "idle" /\ stop = "running" /\ cur < Buffers
  /\ cur' = cur + 1 /\ ppc' = "check"
  /\ UNCHANGED <<slot, meta, written, read, dropped, idx, hpc, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

Check ==
  /\ ppc = "check" /\ idx' = written % Slots
  /\ ppc' = IF FullCheck /\ written - read >= Slots THEN "drop"
            ELSE IF PublishAfterWrite THEN "write" ELSE "publishEarly"
  /\ UNCHANGED <<slot, meta, written, read, dropped, cur, hpc, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

Drop ==
  /\ ppc = "drop" /\ dropped' = dropped + 1
  /\ droppedIds' = droppedIds \cup {cur} /\ ppc' = "signal"
  /\ UNCHANGED <<slot, meta, written, read, cur, idx, hpc, hidx, got,
                 pending, delivered, warned, stop, late>>

PublishEarly ==
  /\ ppc = "publishEarly" /\ written' = written + 1 /\ ppc' = "write"
  /\ UNCHANGED <<slot, meta, read, dropped, cur, idx, hpc, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

WriteBegin ==
  /\ ppc = "write" /\ slot' = [slot EXCEPT ![idx] = Torn] /\ ppc' = "writing"
  /\ UNCHANGED <<meta, written, read, dropped, cur, idx, hpc, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

WriteEnd ==
  /\ ppc = "writing" /\ slot' = [slot EXCEPT ![idx] = cur] /\ ppc' = "meta"
  /\ UNCHANGED <<meta, written, read, dropped, cur, idx, hpc, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

Meta ==
  /\ ppc = "meta" /\ meta' = [meta EXCEPT ![idx] = cur]
  /\ ppc' = IF PublishAfterWrite THEN "publish" ELSE "signal"
  /\ UNCHANGED <<slot, written, read, dropped, cur, idx, hpc, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

Publish ==
  /\ ppc = "publish" /\ written' = written + 1 /\ ppc' = "signal"
  /\ UNCHANGED <<slot, meta, read, dropped, cur, idx, hpc, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

Signal ==
  /\ ppc = "signal" /\ ppc' = "idle"
  /\ pending' = (pending \/ SignalAfterPush)
  /\ UNCHANGED <<slot, meta, written, read, dropped, cur, idx, hpc, hidx, got,
                 delivered, droppedIds, warned, stop, late>>

(* -------- consumer: the signal's event handler in SystemAudioTap --------- *)
\* A cancelled source starts no new handler; one already running carries on.
Wake ==
  /\ hpc = "idle" /\ pending /\ stop /= "returned"
  /\ pending' = FALSE /\ hpc' = "report"
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, hidx, got,
                 delivered, droppedIds, warned, stop, late>>

\* LossReport.warning: it may stay quiet because it warned under a second ago.
Report ==
  /\ hpc = "report" /\ warned' \in {warned, dropped} /\ hpc' = "poll"
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, hidx, got,
                 pending, delivered, droppedIds, stop, late>>

Poll ==
  /\ hpc = "poll"
  /\ IF read < written
       THEN /\ hidx' = read % Slots
            /\ hpc' = IF ReleaseAfterCopy THEN "copy" ELSE "releaseEarly"
       ELSE /\ hpc' = "idle" /\ UNCHANGED hidx
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

ReleaseEarly ==
  /\ hpc = "releaseEarly" /\ read' = read + 1 /\ hpc' = "copy"
  /\ UNCHANGED <<slot, meta, written, dropped, ppc, cur, idx, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

CopyBegin ==
  /\ hpc = "copy" /\ got' = <<slot[hidx], meta[hidx]>> /\ hpc' = "copying"
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, hidx,
                 pending, delivered, droppedIds, warned, stop, late>>

CopyEnd ==
  /\ hpc = "copying"
  /\ hpc' = IF ReleaseAfterCopy THEN "release" ELSE "deliver"
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

Release ==
  /\ hpc = "release" /\ read' = read + 1 /\ hpc' = "deliver"
  /\ UNCHANGED <<slot, meta, written, dropped, ppc, cur, idx, hidx, got,
                 pending, delivered, droppedIds, warned, stop, late>>

Deliver ==
  /\ hpc = "deliver" /\ delivered' = Append(delivered, got) /\ hpc' = "poll"
  /\ late' = (late \/ stop = "returned")
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, hidx, got,
                 pending, droppedIds, warned, stop>>

(* ------------------------- SystemAudioTap.close -------------------------- *)
\* Assumption: AudioDeviceStop waits for a callback in progress to return.
DeviceStop ==
  /\ stop = "running" /\ ppc = "idle" /\ stop' = "deviceStopped"
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, hpc, hidx,
                 got, pending, delivered, droppedIds, warned, late>>

\* signal?.cancel() does not wait for a running handler.
CancelAndReturn ==
  /\ stop = "deviceStopped" /\ stop' = "returned"
  /\ UNCHANGED <<slot, meta, written, read, dropped, ppc, cur, idx, hpc, hidx,
                 got, pending, delivered, droppedIds, warned, late>>

Next ==
  \/ Arrive \/ Check \/ Drop \/ PublishEarly \/ WriteBegin \/ WriteEnd \/ Meta
  \/ Publish \/ Signal \/ Wake \/ Report \/ Poll \/ ReleaseEarly \/ CopyBegin
  \/ CopyEnd \/ Release \/ Deliver \/ DeviceStop \/ CancelAndReturn

Spec == Init /\ [][Next]_vars

(* ------------------------------ promises --------------------------------- *)
Ids(seq) == {seq[i][1] : i \in 1 .. Len(seq)}

\* The IO thread never writes the slot being copied.
NoSharedSlot == ~(hpc = "copying" /\ ppc \in {"writing", "meta"} /\ idx = hidx)

\* What reaches onChunk is whole, has its own count and time, and is in order.
IntactAndInOrder ==
  /\ \A i \in 1 .. Len(delivered) :
       delivered[i][1] \in 1 .. Buffers /\ delivered[i][1] = delivered[i][2]
  /\ \A i \in 1 .. (Len(delivered) - 1) : delivered[i][1] < delivered[i + 1][1]

\* A finished callback's buffer is delivered, waiting, in hand, or counted lost.
NothingVanishes ==
  ppc = "idle" =>
    \A b \in 1 .. cur :
      \/ b \in Ids(delivered) \/ b \in droppedIds
      \/ \E i \in Ix : slot[i] = b /\ written > read
      \/ hpc \in {"copying", "release", "deliver"} /\ got[1] = b

\* While running, audio that is waiting will be picked up.
NoStranding ==
  (stop = "running" /\ ppc = "idle" /\ written > read) => (pending \/ hpc /= "idle")

Settled == stop = "returned" /\ hpc = "idle"
\* After stop(): all captured audio was delivered or counted as dropped.
StopDrains == Settled => \A b \in 1 .. cur : b \in Ids(delivered) \/ b \in droppedIds
\* After stop(): every drop was passed to onWarning.
DropsWarned == Settled => warned = dropped
\* onChunk is never called after stop() has returned.
NothingAfterStop == ~late
=============================================================================
