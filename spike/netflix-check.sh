#!/bin/sh
# One run that checks for quiet, hears a control clip, then Netflix, then the control clip again,
# so that silence from Netflix can be told apart from capture not working at all.
# Run it in a terminal, with Netflix open on a scene with dialogue and PAUSED.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
[ -d "$here/.build/CaptionSpike.app" ] || "$here/make-app.sh"

runner=
follower=
finish() {
    if [ -n "$runner" ]; then
        kill -TERM "$runner" 2>/dev/null || true
        wait "$runner" 2>/dev/null || true
        runner=
    fi
    if [ -n "$follower" ]; then
        kill "$follower" 2>/dev/null || true
        follower=
    fi
}
# Every way out, including Ctrl-D and a failed command, stops the app.
trap finish EXIT
trap 'exit 130' INT HUP TERM

work=$(mktemp -d)
say -o "$work/control.wav" --data-format=LEI16@16000 \
    "This is the control clip. The quick brown fox jumps over the lazy dog."
log="$work/log"
: >"$log"

"$here/run-app.sh" --model medium >"$log" 2>&1 &
runner=$!
tail -f "$log" &
follower=$!

waited=0
until grep -q "listening to" "$log"; do
    kill -0 "$runner" 2>/dev/null && [ "$waited" -lt 600 ] || {
        echo "The app did not start listening."
        exit 1
    }
    sleep 1
    waited=$((waited + 1))
done

mark() { wc -l <"$log" | tr -d ' '; }
between() { sed -n "$(($1 + 1)),$2p" "$log"; }
captions() { between "$1" "$2" | grep '^\[' || true; }
# Any level above zero, or any caption.
sound() {
    between "$1" "$2" | grep -Eq '^signal: .*peak (0\.[0-9]*[1-9]|[1-9])|^\['
}
# Zero levels were reported and nothing else was: a tap that reports nothing is not quiet.
quiet() {
    between "$1" "$2" | grep -q '^signal: ' && ! sound "$1" "$2"
}
# The captions hold at least three of the control clip's words.
heard_control() {
    words=$(captions "$1" "$2" | grep -iowE 'control|quick|brown|fox|lazy|dog' |
        tr '[:upper:]' '[:lower:]' | sort -u | wc -l)
    [ "$words" -ge 3 ]
}
control() {
    printf '\n=== PHASE %s: control clip (keep Netflix paused) ===\n' "$1"
    afplay "$work/control.wav"
    sleep 4
}
yes_no() { if "$@"; then echo yes; else echo NO; fi; }

echo
echo "If macOS asks to allow audio capture, answer it, then press Return here."
echo "Otherwise just press Return."
read -r _

printf '\n=== BASELINE: keep the Mac quiet (Netflix paused, other players and tabs off) ===\n'
start=$(mark)
sleep 8
quiet_end=$(mark)

a=$(mark)
control 1
b=$(mark)

echo
echo "=== PHASE 2: press play on Netflix, then press Return here ==="
read -r _
c=$(mark)
echo "Listening to Netflix for 30 seconds..."
sleep 30
d=$(mark)

echo
echo "Pause Netflix, then press Return here."
read -r _
sleep 3
e=$(mark)
control 3
f=$(mark)

finish

baseline=$(yes_no quiet "$start" "$quiet_end")
before=$(yes_no heard_control "$a" "$b")
netflix=$(yes_no sound "$c" "$d")
after=$(yes_no heard_control "$e" "$f")
printf '\nquiet baseline:       %s\ncontrol words before: %s\n' "$baseline" "$before"
printf 'sound during Netflix: %s\ncontrol words after:  %s\n' "$netflix" "$after"

if [ "$baseline" != yes ]; then
    echo "RESULT: inconclusive. The baseline was not silent, so something else was playing"
    echo "or the tap reported nothing. Quiet the Mac and run again."
elif [ "$before" != yes ] || [ "$after" != yes ]; then
    echo "RESULT: inconclusive. The control clip was not captioned, so this says nothing about"
    echo "Netflix. Check permission and volume."
elif [ "$netflix" != yes ]; then
    echo "RESULT: the tap works but Netflix was silent: it looks blocked (or was muted or paused)."
elif [ -z "$(captions "$c" "$d")" ]; then
    echo "RESULT: not confirmed. There was sound during Netflix but no captions."
else
    printf '\nCaptions heard while Netflix was playing:\n'
    captions "$c" "$d" | grep FINAL || captions "$c" "$d" | tail -n 3
    printf '\nDo these match the Netflix dialogue? [y/N] '
    answer=
    read -r answer || true
    case $answer in
    [yY]*) echo "RESULT: CONFIRMED, Netflix audio is captured." ;;
    *) echo "RESULT: not confirmed. The sound may have come from something else." ;;
    esac
fi
echo "Full log: $log"
