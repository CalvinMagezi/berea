#!/usr/bin/env bash
# Desktop proof only. Needs: Ollama serving, ffmpeg, dart, and under $OUT: data/berea.sqlite,
# data/packs (commentary-{core,mhc,clarke,barnes}.sqlite, topics.sqlite), data/voice, venv with
# sherpa-onnx and numpy. See docs/audio-proof/findings.md.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${OUT:-$HOME/Documents/berea-proof-out}"
dart run tool/brief_proof/brief.dart --selftest --out "$OUT"
for ref in "Acts 3" "Acts 10"; do
  dart run tool/brief_proof/brief.dart --ref "$ref" --out "$OUT" "$@"
done
"$OUT/venv/bin/python" -B tool/brief_proof/voice.py "$OUT"
