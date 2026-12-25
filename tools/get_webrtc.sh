#!/usr/bin/env bash
# Fetches Godot's official WebRTC extension, which desktop builds need to play
# online (browsers have WebRTC built in). Only the platforms we ship are kept.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=1.2.2-stable
SHA256=98e9446921740d995bd9ca1be48798dc3c2ceed51e044a25ce18b3cff11f56e5
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
curl -fsSL -o "$TMP/webrtc.zip" "https://github.com/godotengine/webrtc-native/releases/download/$VERSION/godot-extension-webrtc_native.zip"
echo "$SHA256  $TMP/webrtc.zip" | sha256sum -c --quiet
unzip -qo "$TMP/webrtc.zip" 'addons/webrtc_native/LICENSE*' 'addons/webrtc_native/*.gdextension' \
	'addons/webrtc_native/lib/*.linux.*.x86_64.so' 'addons/webrtc_native/lib/*.windows.*.x86_64.dll'
# Godot 4.8 crashes on exit if it first discovers an extension during --import,
# so list it up front, as the editor would.
mkdir -p .godot
LIST=.godot/extension_list.cfg
grep -qs webrtc_native "$LIST" || echo "res://addons/webrtc_native/webrtc_native.gdextension" >> "$LIST"
echo "WebRTC $VERSION is in addons/webrtc_native"
