#!/bin/sh
# Fetches and converts the Opus-MT English to Chinese model for `captions --translate opus`.
# Everything goes under ~/Library/Caches/cc-everything/translation, nothing into the repository.
# Needs uv. Downloads about 300 MB of model, plus torch for the throwaway conversion environment.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cache=${CAPTIONS_TRANSLATION_CACHE:-$HOME/Library/Caches/cc-everything/translation}
python=3.12.16
revision=408d9bc410a388e1d9aef112a2daba955b945255
source="$cache/hf-$revision"
model="$cache/opus-ct2-$revision"

mkdir -p "$source"
while read -r sum name; do
    if [ -f "$source/$name" ] && echo "$sum  $source/$name" | shasum -a 256 -c - >/dev/null 2>&1; then
        continue
    fi
    echo "downloading $name"
    curl -sSfL -o "$source/$name" \
        "https://huggingface.co/Helsinki-NLP/opus-mt-en-zh/resolve/$revision/$name"
    echo "$sum  $source/$name" | shasum -a 256 -c - >/dev/null
done <"$here/model.sha256"

install() { # environment requirements
    uv venv --quiet --allow-existing --python "$python" "$1"
    uv pip sync --quiet --require-hashes --python "$1/bin/python" "$2"
}
install "$cache/venv" "$here/requirements.txt"

if [ ! -f "$model/model.bin" ]; then
    echo "converting the model"
    trap 'rm -rf "$cache/convert-venv" "$model.partial"' EXIT
    trap 'exit 130' INT TERM HUP
    install "$cache/convert-venv" "$here/convert-requirements.txt"
    rm -rf "$model.partial"
    # The weights are a pickle. torch loads them weights-only by default since 2.6.
    HF_HUB_OFFLINE=1 "$cache/convert-venv/bin/python" -I -c '
import sys
from ctranslate2.converters import TransformersConverter
TransformersConverter(sys.argv[1], copy_files=["source.spm", "target.spm"]).convert(sys.argv[2])
' "$source" "$model.partial"
    rm -rf "$model"
    mv "$model.partial" "$model"
fi
echo "ready: $model"
