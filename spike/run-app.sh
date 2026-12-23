#!/bin/sh
# Runs captions as an app (see make-app.sh) and shows its output here. Takes the same arguments.
# The app is built only if missing; run make-app.sh after changing the code.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
app="$here/.build/CaptionSpike.app"
[ -d "$app" ] || "$here/make-app.sh"

# The app does not start in this directory, so a file path has to be absolute.
count=$#
previous=
while [ "$count" -gt 0 ]; do
    argument=$1
    shift
    if [ "$previous" = --file ]; then
        case $argument in /*) ;; *) argument="$PWD/$argument" ;; esac
    fi
    set -- "$@" "$argument"
    previous=$argument
    count=$((count - 1))
done

logs=$(mktemp -d)
: >"$logs/out"
: >"$logs/err"
tail_out=
tail_err=
cleanup() {
    for tail_pid in $tail_out $tail_err; do kill "$tail_pid" 2>/dev/null || true; done
    rm -rf "$logs"
}
trap cleanup EXIT
# Ctrl-C does not reach an app started by open. Remember it and pass it on below, to the one
# instance started here, which names itself on stderr once it can stop cleanly.
pending=
trap 'pending=1' INT TERM HUP

tail -f "$logs/out" &
tail_out=$!
tail -f "$logs/err" >&2 &
tail_err=$!

[ -z "$pending" ] || exit 130
open -n -W --stdout "$logs/out" --stderr "$logs/err" "$app" --args "$@" &
opener=$!

# A signal sent to the whole process group also ends `open` and `sleep`, but not the app. So carry
# on until a pending signal has been passed on, giving up on an app that never names itself.
tries=0
while kill -0 "$opener" 2>/dev/null || { [ -n "$pending" ] && [ "$tries" -lt 50 ]; }; do
    kill -0 "$opener" 2>/dev/null || tries=$((tries + 1))
    if [ -n "$pending" ]; then
        app_pid=$(sed -n 's/^pid \([0-9][0-9]*\)$/\1/p' "$logs/err" | head -n 1)
        if [ -n "$app_pid" ]; then
            pending=
            kill -INT "$app_pid" 2>/dev/null || true
        fi
    fi
    sleep 0.2 || true
done
sleep 1 || true
