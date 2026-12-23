#!/bin/sh
# Builds cc-helper and puts it where Tauri looks for the app's sidecar. It only builds.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
# Elsewhere than macOS there is no helper yet, and Tauri is not told of one.
[ "$(uname -s)" = Darwin ] || exit 0
cd "$here"
swift build -c release --product cc-helper
binaries="$here/../apps/desktop/src-tauri/binaries"
mkdir -p "$binaries"
built="$(swift build -c release --show-bin-path)/cc-helper"
# Left alone when unchanged, so that cargo does not rebuild the app each time.
cmp -s "$built" "$binaries/cc-helper-aarch64-apple-darwin" ||
  cp "$built" "$binaries/cc-helper-aarch64-apple-darwin"
