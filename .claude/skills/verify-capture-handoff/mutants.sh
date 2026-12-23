#!/usr/bin/env bash
# Proves the safety checks can fail: each broken model must violate an invariant.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
jar="${XDG_CACHE_HOME:-$HOME/.cache}/tla2tools/v1.8.0/tla2tools.jar"
[ -f "$jar" ] || { echo "run check.sh first to fetch TLC" >&2; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cp "$here"/CaptureHandoff.tla "$work"; cd "$work"
bad=0
for flag in FullCheck PublishAfterWrite ReleaseAfterCopy SignalAfterPush; do
  sed "s/$flag = TRUE/$flag = FALSE/" "$here/safe.cfg" > m.cfg
  status=0
  java -cp "$jar" tlc2.TLC -deadlock -noGenerateSpecTE -metadir "$work/s-$flag" \
    -config m.cfg CaptureHandoff.tla > m.out 2>&1 || status=$?
  hit="$(grep -Eo 'Invariant [A-Za-z]+ is violated' m.out | head -1 || true)"
  if [ "$status" = 12 ]; then echo "caught  $flag = FALSE: $hit"; else echo "MISSED  $flag = FALSE (exit $status)"; bad=1; fi
done
# Some invariants sit behind others in safe.cfg, or a mutant trips the wrong one first,
# so check these pairs alone.
for pair in FullCheck:IntactAndInOrder ReleaseAfterCopy:NoSharedSlot; do
  flag="${pair%:*}"; inv="${pair#*:}"
  sed -e "s/$flag = TRUE/$flag = FALSE/" -e "/^INVARIANT/d" "$here/safe.cfg" > m.cfg
  echo "INVARIANT $inv" >> m.cfg
  status=0
  java -cp "$jar" tlc2.TLC -deadlock -noGenerateSpecTE -metadir "$work/s-$inv" \
    -config m.cfg CaptureHandoff.tla > m.out 2>&1 || status=$?
  if [ "$status" = 12 ]; then echo "caught  $flag = FALSE: $inv alone"; else echo "MISSED  $inv (exit $status)"; bad=1; fi
done
exit $bad
