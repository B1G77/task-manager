#!/bin/bash
# Assembles Task Manager.app from the SwiftPM executables.
# Usage: ./build.sh [debug|release]   (release is universal; see ARCHS below)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/Task Manager.app"

# SwiftUI's @State/@Binding are macros, and their plugin (libSwiftUIMacros.dylib) ships
# only inside Xcode — a Command Line Tools toolchain fails with "plugin for module
# 'SwiftUIMacros' not found". Point at Xcode without needing `sudo xcode-select -s`.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

# A release ships to both architectures, because the README and the site both promise
# Intel. A debug build stays native — cross-compiling doubles the build for no gain
# on the machine doing the building.
# Empty-array expansion is an "unbound variable" under `set -u` in bash 3.2, which is
# what macOS ships — so a debug build cannot just expand an empty ARCHS.
if [ "$CONFIG" = release ]; then
    ARCHS=(--arch arm64 --arch x86_64)
else
    ARCHS=()
fi
archs() { [ ${#ARCHS[@]} -eq 0 ] || printf '%s\n' "${ARCHS[@]}"; }

swift build -c "$CONFIG" --package-path "$ROOT" $(archs)
BIN="$(swift build -c "$CONFIG" --package-path "$ROOT" $(archs) --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/TaskManager" "$APP/Contents/MacOS/TaskManager"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
# The icon is generated, not tracked: make it on a fresh checkout.
if [ ! -f "$ROOT/Resources/Icon.icns" ]; then
    ICONSET="$(mktemp -d)/Icon.iconset"
    swift "$ROOT/Tools/make-icon.swift" "$ICONSET"
    iconutil -c icns "$ICONSET" -o "$ROOT/Resources/Icon.icns"
fi
cp "$ROOT/Resources/Icon.icns" "$APP/Contents/Resources/Icon.icns"
# The MIT license requires the notice to ship with the app.
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"

# The ⌘⇧Esc helper; the app installs it as a per-user launch agent.
LAUNCHER="$APP/Contents/Library/LoginItems/Task Manager Launcher.app"
mkdir -p "$LAUNCHER/Contents/MacOS"
cp "$BIN/TaskManagerLauncher" "$LAUNCHER/Contents/MacOS/TaskManagerLauncher"
cp "$ROOT/Resources/Launcher/Info.plist" "$LAUNCHER/Contents/Info.plist"

# Debug symbols embed the absolute build path (and so the builder's home folder).
strip -S "$APP/Contents/MacOS/TaskManager" "$LAUNCHER/Contents/MacOS/TaskManagerLauncher"

# Ad-hoc signing so the Apple Events prompt (Startup apps tab) has a stable identity
# to attach the TCC grant to. Without it macOS re-prompts on every launch.
# Copied files can carry extended attributes, which codesign rejects.
# launchd may touch the helper bundle while it is rebuilt, so retry once.
xattr -cr "$APP"
codesign --force --deep --sign - "$APP" || { sleep 1; xattr -cr "$APP"; codesign --force --deep --sign - "$APP"; }

echo "Built: $APP"
echo "Run:   open '$APP'"
