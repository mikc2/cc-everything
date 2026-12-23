#!/usr/bin/env bash
# Exit 0: covered code unchanged and the model gives the expected results.
# Exit 1: a model result differs from the expected one. Exit 2: covered code changed.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
version=v1.8.0
sha=b6cd3c359d6b9f5ee8af6699fb8e0e87606cbbff644954fbe79fd8f4b68da6f7
jar="${XDG_CACHE_HOME:-$HOME/.cache}/tla2tools/$version/tla2tools.jar"
if [ ! -f "$jar" ]; then
  mkdir -p "$(dirname "$jar")"
  curl -fsSL -o "$jar.part" "https://github.com/tlaplus/tlaplus/releases/download/$version/tla2tools.jar"
  mv "$jar.part" "$jar"
fi
[ "$(shasum -a 256 "$jar" | cut -d' ' -f1)" = "$sha" ] || { echo "checksum mismatch: $jar" >&2; exit 1; }

changed=0
while read -r hash file; do
  if [ "$(git hash-object "$root/$file" 2>/dev/null)" != "$hash" ]; then
    echo "COVERED CODE CHANGED: $file"; changed=1
  fi
done < "$here/coverage.txt"

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
cp "$here"/*.tla "$here"/*.cfg "$work"
cd "$work"
failed=0
run() { # config expected-invariant-or-empty
  status=0
  java -XX:+UseParallelGC -cp "$jar" tlc2.TLC -deadlock -noGenerateSpecTE \
    -metadir "$work/states-$1" -config "$1.cfg" CaptureHandoff.tla >"$1.out" 2>&1 || status=$?
  states="$(grep -Eo '[0-9]+ distinct states found' "$1.out" | tail -1 || true)"
  if [ -z "$2" ] && [ "$status" = 0 ]; then echo "PASS  $1 ($states)"
  elif [ -n "$2" ] && [ "$status" = 12 ] && grep -q "Invariant $2 is violated" "$1.out"; then
    echo "KNOWN FINDING still present: $2"
  else echo "UNEXPECTED $1 (TLC exit $status)"; cat "$1.out"; failed=1; fi
  if [ "${TRACE:-}" = 1 ]; then cat "$1.out"; fi
}
run safe ""
run finding-stop-drains StopDrains
run finding-drops-warned DropsWarned
run finding-after-stop NothingAfterStop
[ "$failed" = 0 ] || exit 1
[ "$changed" = 0 ] || { echo "Update the model to match the code, then coverage.txt. See SKILL.md."; exit 2; }
