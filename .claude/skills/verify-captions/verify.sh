#!/usr/bin/env bash
# Drives the captions command-line tool in spike/ with audio files. Never captures system audio.
# usage: verify.sh build|doctor|caption [args]|silent|stop|options   (RUN_ID groups the evidence)
set -uo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
bin="$root/spike/.build/release/captions"
stamp="$root/spike/.build/verify-source-hash"
RUN_ID="${RUN_ID:-$(date +%Y%m%d-%H%M%S)}"
evidence="$root/docs/verification/$RUN_ID"
words="lighthouse keeper painted purple bicycles afternoon"
text="The lighthouse keeper painted seven purple bicycles yesterday afternoon."
work="$(mktemp -d)"; pid=
trap '[ -n "$pid" ] && kill -KILL "$pid" 2>/dev/null; rm -rf "$work"' EXIT
trap 'exit 130' INT TERM HUP

source_hash() {
  (cd "$root/spike" && find Package.swift Package.resolved Sources -type f | LC_ALL=C sort |
    xargs shasum -a 256 | shasum -a 256 | cut -d' ' -f1)
}
say_wav() { say -v Samantha -o "$1" --data-format=LEI16@16000 "$2"; }
silent_wav() {
  python3 -I -c 'import sys,wave
w=wave.open(sys.argv[1],"wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
w.writeframes(bytes(16000*2*4))' "$1"
}
# run NAME [args...]: runs the tool, records everything, sets $out $err $code.
# With SIGNAL set, sends it two seconds after the tool starts listening.
run() {
  local name=$1; shift
  local dir="$evidence/$name"; mkdir -p "$dir"
  out="$dir/stdout"; err="$dir/stderr"
  echo "$bin $*" >"$dir/command"
  "$bin" "$@" >"$out" 2>"$err" &
  pid=$!
  local waited=0 sent=
  while kill -0 "$pid" 2>/dev/null; do
    if [ -n "${SIGNAL:-}" ] && [ -z "$sent" ] && grep -q '^listening to' "$err"; then
      sleep 2; kill "-$SIGNAL" "$pid"; sent=1; echo "sent SIG$SIGNAL to $pid" >>"$dir/command"
    fi
    if [ "$waited" -ge "${DEADLINE:-600}" ]; then
      echo "deadline passed; killing $pid" >>"$dir/command"; kill -KILL "$pid"; break
    fi
    sleep 1; waited=$((waited + 1))
  done
  wait "$pid"; code=$?; pid=
  echo "$code" >"$dir/exit"
}
fail=0
check() { # description command...
  local what=$1; shift
  if "$@"; then echo "ok    $what"; else echo "FAIL  $what"; fail=1; fi
}
summary_present() { grep -q '^worst audio backlog:' "$err" && grep -q '^audio chunks:' "$err"; }
no_errors() { ! grep -q 'transcription error:' "$err"; }
heard_words() {
  local found=0 w
  for w in $words; do grep ' FINAL ' "$out" | grep -qiw "$w" && found=$((found + 1)); done
  echo "      $found of 6 marker words in FINAL lines"
  [ "$found" -ge 4 ]
}
sound_chunks() { grep -Eq '^audio chunks: [0-9]+, with sound: [1-9]' "$err"; }
caption_checks() {
  check "exit 0" test "$code" = 0
  check "no transcription errors" no_errors
  check "summary printed" summary_present
  check "audio had sound" sound_chunks
  check "the spoken sentence was captioned" heard_words
  grep '^lag' "$err" | sed 's/^/      /'
}
chunks() { sed -n 's/^audio chunks: \([0-9]*\),.*/\1/p' "$err"; }
stopped_cleanly() { [ "$code" = 0 ] && summary_present && grep -q ' FINAL ' "$out"; }
early() { local n; n=$(chunks); [ -n "$n" ] && [ -n "$1" ] && [ $((n * 2)) -lt "$1" ]; }
need_binary() {
  [ -x "$bin" ] && [ -f "$stamp" ] && [ "$(cat "$stamp")" = "$(source_hash)" ] && return
  echo "binary missing or older than the sources; run: $0 build" >&2; exit 1
}

cmd="${1:-}"
case "$cmd" in
  build)
    (cd "$root/spike" && swift build -c release) || exit 1
    source_hash >"$stamp"; echo "built $bin" ;;
  doctor)
    need_binary; echo "ok    binary matches the sources"
    run doctor --model huge
    check "bad option exits 64 with usage" test "$code" = 64
    check "usage text on stderr" grep -q '^usage: captions' "$err"
    cache="$HOME/Library/Caches/MoonshineModels"
    if [ -n "$(ls "$cache" 2>/dev/null)" ]; then echo "ok    some model is cached, not necessarily the one you will use ($cache)"
    else echo "note  no model cached; the first run downloads it (network, several hundred MB)"; fi
    echo "note  capture permission cannot be checked here" ;;
  caption)
    need_binary; say_wav "$work/speech.wav" "$text"
    shift; run caption --file "$work/speech.wav" "$@"; caption_checks ;;
  silent)
    # Negative control: the caption checks must reject silence.
    need_binary; silent_wav "$work/silence.wav"
    run silent --file "$work/silence.wav"
    check "exit 0" test "$code" = 0
    check "summary reports no chunk with sound" grep -Eq '^audio chunks: [0-9]+, with sound: 0,' "$err"
    check "no captions" test ! -s "$out"
    check "the sound check rejects silence" eval '! sound_chunks'
    check "the word check rejects silence" eval '! heard_words' ;;
  stop)
    need_binary; say_wav "$work/long.wav" "$text $text $text $text"
    run end-of-file --file "$work/long.wav"
    check "end of file: exit 0, summary, FINAL line" stopped_cleanly
    full=$(chunks)
    run seconds --file "$work/long.wav" --seconds 3
    check "--seconds 3: exit 0, summary, FINAL line" stopped_cleanly
    check "--seconds 3 stopped early ($(chunks) of $full chunks)" early "$full"
    SIGNAL=INT run interrupt --file "$work/long.wav"
    check "Ctrl-C (SIGINT): exit 0, summary, FINAL line" stopped_cleanly
    check "Ctrl-C was sent" grep -q '^sent SIGINT' "$evidence/interrupt/command"
    check "Ctrl-C stopped early ($(chunks) of $full chunks)" early "$full" ;;
  options)
    need_binary
    for args in "--model huge" "--seconds 0" "--seconds" "--bogus 1"; do
      run "options-$(echo "$args" | tr -cd 'a-z0-9')" $args
      check "'$args' exits 64 with usage" eval '[ "$code" = 64 ] && grep -q "^usage:" "$err"'
    done ;;
  *) sed -n '2,3p' "$0"; exit 64 ;;
esac
[ "$cmd" = build ] || echo "evidence: docs/verification/$RUN_ID"
exit $fail
