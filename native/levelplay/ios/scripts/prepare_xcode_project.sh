#!/usr/bin/env bash
# Run after `godot --export-debug "iOS" <dir>/LiShiMahjong.ipa` (export_project_only=true) on a
# Mac: adds $(inherited), localized InfoPlist.strings and a shared scheme to the generated
# project, writes the Podfile (LevelPlay + Meta adapter + the two local bridge pods) and
# runs `pod install`. Afterwards open <dir>/LiShiMahjong.xcworkspace (not the .xcodeproj).
#
#   native/levelplay/ios/scripts/prepare_xcode_project.sh <export_dir>
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
EXPORT_DIR="${1:?usage: prepare_xcode_project.sh <export_dir>}"
EXPORT_DIR="$(cd "$EXPORT_DIR" && pwd)"

command -v pod >/dev/null || { echo "CocoaPods not found: brew install cocoapods" >&2; exit 1; }

ruby "$HERE/prepare_xcode_project.rb" "$EXPORT_DIR" "$ROOT"
if [ "${LISHI_SIMULATOR_ARM64:-}" = "1" ]; then
  if grep -E -q '\$\((PROJECT_DIR|SRCROOT)\)/\*\*' "$EXPORT_DIR"/*.xcodeproj/project.pbxproj; then
    echo "[prepare] ERROR: recursive PROJECT_DIR/SRCROOT search path still in project.pbxproj" >&2
    exit 1
  fi
fi
(cd "$EXPORT_DIR" && pod install --repo-update)
# CocoaPods puts "${PODS_ROOT}/<Pod>/..." (parent of *.xcframework) on
# FRAMEWORK_SEARCH_PATHS before "${PODS_XCFRAMEWORKS_BUILD_DIR}/...". Xcode's
# linker resolves *.xcframework inside -F and picks the ios-arm64 device slice
# when building for arm64 simulator, failing with "built for 'iOS'". Drop any
# PODS_ROOT framework search path that holds a raw .xcframework (and any direct
# .xcframework/ios-arm64 path) so ld uses XCFrameworkIntermediates instead.
if [ "${LISHI_SIMULATOR_ARM64:-}" = "1" ]; then
  python3 - "$EXPORT_DIR/Pods" <<'PY'
import pathlib, re, sys
pods_root = pathlib.Path(sys.argv[1])
device_pat = re.compile(r'"[^"]*?\.xcframework/ios-arm64"')
pods_var_pat = re.compile(r'"\$\{PODS_ROOT\}/([^"]+)"')
n = 0
for cfg in pods_root.rglob("*.xcconfig"):
    text = cfg.read_text()
    new, k = device_pat.subn("", text)
    def replace_pods_dir(m):
        rel = m.group(1)
        d = pods_root / rel
        if d.is_dir() and any(d.glob("*.xcframework")) and not any(d.glob("*.framework")):
            return ""
        return m.group(0)
    new2, _ = pods_var_pat.subn(replace_pods_dir, new)
    # Count actual removals from pods_var_pat
    removed_vars = len(pods_var_pat.findall(new)) - len(pods_var_pat.findall(new2))
    total = k + removed_vars
    if "FBAudienceNetwork/Dynamic" in new2:
        sys.exit(f"[prepare] ERROR: raw FBAudienceNetwork/Dynamic still in {cfg}")
    if total:
        cfg.write_text(new2)
        n += total
        print(f"[prepare] {cfg.name}: removed {total} raw/device xcframework path(s)")
print(f"[prepare] simulator link: removed {n} raw/device xcframework search path(s)")
PY
fi
if ! grep -R -q 'LiShiStoreKitBridge' "$EXPORT_DIR/Pods/Target Support Files" ; then
  echo "[prepare] LiShiStoreKitBridge is not in the Pods xcconfigs" >&2
  exit 1
fi
if ! grep -R -q 'LiShiNotificationsBridge' "$EXPORT_DIR/Pods/Target Support Files" ; then
  echo "[prepare] LiShiNotificationsBridge is not in the Pods xcconfigs" >&2
  exit 1
fi
echo "[prepare] Done. Open $(ls -d "$EXPORT_DIR"/*.xcworkspace | head -n 1)"
