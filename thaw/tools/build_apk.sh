#!/bin/bash
# Exports the Android APK headlessly and signs it. Output: build/THAW.apk
set -e
cd "$(dirname "$0")/.."
mkdir -p build
python3 tools/gen_audio.py >/dev/null
GODOT=${GODOT:-/opt/godot/Godot_v4.3-stable_linux.x86_64}
$GODOT --headless --import >/dev/null 2>&1 || true
$GODOT --headless --export-release Android build/THAW-unsigned.apk 2>&1 | grep -vE "^\s*$" | tail -5
python3 tools/sign_apk.py build/THAW-unsigned.apk build/THAW.apk
rm -f build/THAW-unsigned.apk
