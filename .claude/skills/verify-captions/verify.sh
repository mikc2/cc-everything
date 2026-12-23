#!/usr/bin/env bash
# Drives the captions command-line tool in spike/ with audio files. Never captures system audio.
# usage: verify.sh build|doctor|caption [args]|silent|stop|options|translate   (RUN_ID groups the evidence)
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
  (cd "$root/spike" && find Package.swift Package.resolved Sources translator -type f ! -path '*/__pycache__/*' | LC_ALL=C sort |
    xargs shasum -a 256 | shasum -a 256 | cut -d' ' -f1)
}
say_wav() { say -v Samantha -o "$1" --data-format=LEI16@16000 "$2"; }
silent_wav() {
  python3 -I -c 'import sys,wave
w=wave.open(sys.argv[1],"wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
w.writeframes(bytes(16000*2*4))' "$1"
}
# run NAME [args...]: runs the tool, records everything, sets $out $err $code.
# With SIGNAL set, sends it two seconds after the tool starts listening; with GROUP set too, to
# the tool's whole process group, as Ctrl-C in a terminal does.
run() {
  local name=$1; shift
  local dir="$evidence/$name"; mkdir -p "$dir"
  out="$dir/stdout"; err="$dir/stderr"
  echo "$bin $*" >"$dir/command"
  [ -z "${GROUP:-}" ] || set -m
  "$bin" "$@" >"$out" 2>"$err" &
  pid=$!
  set +m
  local waited=0 sent=
  while kill -0 "$pid" 2>/dev/null; do
    if [ -n "${SIGNAL:-}" ] && [ -z "$sent" ] && grep -q '^listening to' "$err"; then
      sleep 2; sent=1
      if [ -n "${GROUP:-}" ]; then
        kill "-$SIGNAL" -- "-$pid"; echo "sent SIG$SIGNAL to group $pid" >>"$dir/command"
      else
        kill "-$SIGNAL" "$pid"; echo "sent SIG$SIGNAL to $pid" >>"$dir/command"
      fi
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
finals() { grep -c ' FINAL ' "$out"; }
translations() { grep -Ec '^\[[^]]*\] ZH  ' "$out"; }
every_line_translated() {
  local n; n=$(finals)
  [ "$n" -gt 0 ] && [ "$(translations)" = "$n" ] && ! grep -q ' ZH-FAILED ' "$out" &&
    grep -q "^translation: $n ok, 0 failed" "$err"
}
chinese_shown() { grep -E '\] ZH  ' "$out" | perl -CSD -ne '$found = 1 if /\p{Han}/; END { exit !$found }'; }
helper_pid() { sed -n 's/^translator helper pid \([0-9]*\) .*/\1/p' "$err"; }
helper_gone() {
  local p tries=0; p=$(helper_pid); [ -n "$p" ] || return 1
  while kill -0 "$p" 2>/dev/null; do
    tries=$((tries + 1)); [ "$tries" -lt 50 ] || return 1; sleep 0.1
  done
}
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
    if ls "$HOME"/Library/Caches/cc-everything/translation/opus-ct2-*/model.bin >/dev/null 2>&1
    then echo "ok    Opus-MT is set up"
    else echo "note  Opus-MT is not set up; the translate drive needs spike/translator/setup-opus.sh"; fi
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
    for args in "--model huge" "--seconds 0" "--seconds" "--bogus 1" "--translate bogus" \
      "--translate" "--compare x --file y"; do
      run "options-$(echo "$args" | tr -cd 'a-z0-9')" $args
      check "'$args' exits 64 with usage" eval '[ "$code" = 64 ] && grep -q "^usage:" "$err"'
    done ;;
  translate)
    # Needs spike/translator/setup-opus.sh to have been run.
    need_binary
    say_wav "$work/two.wav" "$text [[slnc 2000]] $text"

    run opus --file "$work/two.wav" --translate opus
    caption_checks
    check "two or more FINAL lines" test "$(finals)" -ge 2
    check "every FINAL line has a translation" every_line_translated
    check "the translations are Chinese" chinese_shown
    check "helper gone afterwards" helper_gone
    grep -E '^translat' "$err" | sed 's/^/      /'
    saved=$out

    # Negative control: a translator that dies after one line must show up as a failure.
    CAPTIONS_OPUS_HELPER="$root/spike/translator/stub_helper.py" CAPTIONS_STUB=die:1 \
      run dies --file "$work/two.wav" --translate opus
    check "dying translator: exit 1" test "$code" = 1
    check "dying translator: captions still finish" summary_present
    check "dying translator: a ZH-FAILED line" grep -q ' ZH-FAILED ' "$out"
    check "dying translator: every FINAL line accounted for" \
      test $(($(translations) + $(grep -c ' ZH-FAILED ' "$out"))) = "$(finals)"
    check "dying translator: counted in the summary" grep -Eq '^translation: 1 ok, [1-9][0-9]* failed' "$err"
    check "dying translator: the translation check rejects it" eval '! every_line_translated'

    CAPTIONS_TRANSLATION_CACHE="$work/nowhere" run missing --file "$work/two.wav" --translate opus
    check "missing setup: exit 1" test "$code" = 1
    check "missing setup: says what to run" grep -q 'setup-opus.sh' "$err"
    check "missing setup: no captions started" test ! -s "$out"

    say_wav "$work/long.wav" "$text $text $text $text"
    SIGNAL=INT GROUP=1 run group-interrupt --file "$work/long.wav" --translate opus
    check "Ctrl-C to the group was sent" grep -q '^sent SIGINT to group' "$evidence/group-interrupt/command"
    check "Ctrl-C to the group: exit 0, summary" stopped_cleanly
    check "Ctrl-C to the group: the open line was still translated" every_line_translated
    check "Ctrl-C to the group: helper gone" helper_gone

    SIGNAL=KILL run parent-killed --file "$work/long.wav" --translate opus
    check "captions was killed" test "$code" = 137
    check "parent killed: helper gone" helper_gone

    run compare --compare "$saved"
    check "compare: report printed" grep -q '^| model load |' "$out"
    check "compare: Opus column has Chinese" eval \
      'grep "^| 1 |" "$out" | perl -CSD -ne "\$f = 1 if /\p{Han}/; END { exit !\$f }"'
    if grep -q '^apple: NOT RUN' "$out"; then
      echo "note  Apple translation NOT RUN: $(sed -n 's/^apple: NOT RUN: //p' "$out")"
      check "compare: exit 1 because a translator did not run" test "$code" = 1
    else
      check "compare: exit 0, both ran" test "$code" = 0
    fi ;;
  *) sed -n '2,3p' "$0"; exit 64 ;;
esac
[ "$cmd" = build ] || echo "evidence: docs/verification/$RUN_ID"
exit $fail
