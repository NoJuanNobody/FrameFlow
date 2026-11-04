#!/usr/bin/env bash
# Derive slow motion, normal, time-lapse, and cinematic files with desktop ffmpeg.
# The stride math lives in lib/derive and is executed by bin/derive.dart.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

if ! command -v dart >/dev/null 2>&1; then
  echo "dart is not on PATH. Add the Flutter SDK bin directory, then retry." >&2
  exit 127
fi

exec dart run bin/derive.dart "$@"
