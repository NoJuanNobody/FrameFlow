#!/usr/bin/env bash
# Time a full decode of one file. RAW formats are out of scope.
# Usage: tools/benchmark_decode.sh path/to/clip.mov
set -euo pipefail
if [[ $# -ne 1 ]]; then
  echo "Usage: tools/benchmark_decode.sh <video>" >&2
  exit 64
fi
lower="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
case "$lower" in
  *.braw|*.dng|*.ari)
    echo "ProRes RAW, BRAW, and CinemaDNG are not decoded by FrameFlow." >&2
    exit 65
    ;;
esac
ffmpeg -hide_banner -benchmark -i "$1" -f null -
