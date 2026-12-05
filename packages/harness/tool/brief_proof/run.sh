#!/usr/bin/env bash
# Desktop proof only, no model. Needs: ffmpeg, dart, and under $OUT: data/berea.sqlite,
# data/packs (commentary-{core,mhc,clarke,barnes}.sqlite, topics.sqlite), data/voice, venv with
# sherpa-onnx and numpy. See docs/audio-proof/findings.md.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${OUT:-$HOME/Documents/berea-proof-out}"
dart run tool/brief_proof/brief.dart --selftest --out "$OUT"
dart run tool/brief_proof/brief.dart --out "$OUT" "$@"
"$OUT/venv/bin/python" -B tool/brief_proof/voice.py "$OUT"
"$OUT/venv/bin/python" -B tool/brief_proof/voices.py "$OUT"
