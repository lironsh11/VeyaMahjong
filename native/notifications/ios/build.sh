#!/usr/bin/env bash
# Builds the LiShiNotifications Godot iOS plugin (macOS + Xcode only):
#   ios/plugins/LiShiNotifications/LiShiNotifications.debug.xcframework
#   ios/plugins/LiShiNotifications/LiShiNotifications.release.xcframework
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
# shellcheck source=../../levelplay/ios/scripts/common.sh
source "$ROOT/native/levelplay/ios/scripts/common.sh"

require_macos
ensure_godot_headers
build_gdip_xcframeworks LiShiNotifications "$ROOT/ios/plugins/LiShiNotifications" "$HERE/godot" \
    "$HERE/godot/lishi_notifications.mm"
