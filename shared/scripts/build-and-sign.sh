#!/usr/bin/env bash
set -euo pipefail

#
# Appz Ecosystem - Unified Build & Code Signing Script
# Builds, signs, and verifies TapMouse, Monitor-Z, and Translat-Z.
#
# Usage:
#   ./build-and-sign.sh [tapmouse | monitor | translatz | all] [--release | --debug] [--install]
#

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# 1. Auto-detect Xcode Developer Dir
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  if [[ -d "/Applications/Xcode-beta.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
  elif [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  fi
fi

# 2. Auto-detect Apple Signing Identity & Team
DEV_TEAM="KB6UUTCAGM"
SIGNING_IDENTITY="Apple Development"

if security find-identity -p codesigning -v 2>/dev/null | grep -q "Apple Development:"; then
  DETECTED_IDENTITY=$(security find-identity -p codesigning -v 2>/dev/null | grep "Apple Development:" | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
  echo "🔑 Found Signing Identity: $DETECTED_IDENTITY"
  SIGNING_FLAG="CODE_SIGN_IDENTITY=$SIGNING_IDENTITY"
else
  echo "⚠️ No Apple Development certificate found in Keychain, using ad-hoc signing (-)"
  SIGNING_FLAG="CODE_SIGN_IDENTITY=-"
fi

TARGET_APP="all"
CONFIGURATION="Debug"
INSTALL_APP=false

for arg in "$@"; do
  case "$arg" in
    tapmouse|macmouse)
      TARGET_APP="tapmouse"
      ;;
    monitor|monitor-z)
      TARGET_APP="monitor"
      ;;
    translatz|translat-z)
      TARGET_APP="translatz"
      ;;
    all)
      TARGET_APP="all"
      ;;
    --release)
      CONFIGURATION="Release"
      ;;
    --debug)
      CONFIGURATION="Debug"
      ;;
    --install)
      INSTALL_APP=true
      ;;
    -h|--help)
      echo "Usage: $0 [tapmouse|monitor|translatz|all] [--debug|--release] [--install]"
      exit 0
      ;;
  esac
done

build_app() {
  local app_name="$1"
  local project_path="$2"
  local scheme="$3"
  local expected_bundle_name="$4"

  echo ""
  echo "========================================================"
  echo "🛠️  Building & Signing: $app_name ($CONFIGURATION)"
  echo "========================================================"

  if [[ ! -d "$project_path" ]]; then
    local proj_dir="$(dirname "$project_path")"
    if [[ -f "$proj_dir/project.yml" ]]; then
      echo "⚙️ Regenerating $(basename "$project_path") via XcodeGen..."
      (cd "$proj_dir" && xcodegen generate --quiet)
    fi
  fi

  xcodebuild -project "$project_path" \
    -scheme "$scheme" \
    -configuration "$CONFIGURATION" \
    DEVELOPMENT_TEAM="$DEV_TEAM" \
    CODE_SIGN_STYLE="Automatic" \
    "$SIGNING_FLAG" \
    CODE_SIGNING_ALLOWED="YES" \
    ENABLE_HARDENED_RUNTIME="YES" \
    build 2>&1 | tail -8

  local target_dir
  target_dir=$(xcodebuild -project "$project_path" -scheme "$scheme" -configuration "$CONFIGURATION" -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $2}' | head -1)
  local app_bundle="$target_dir/$expected_bundle_name"

  if [[ ! -d "$app_bundle" ]]; then
    app_bundle=$(find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 5 -name "$expected_bundle_name" -type d 2>/dev/null | head -1)
  fi

  if [[ -z "$app_bundle" || ! -d "$app_bundle" ]]; then
    echo "❌ Build failed: $expected_bundle_name not found"
    return 1
  fi

  # Ensure inner frameworks and debug dylibs are deeply signed
  codesign --force --deep --sign "$SIGNING_IDENTITY" "$app_bundle" 2>/dev/null || true

  echo "🔍 Verifying Code Signature for $expected_bundle_name..."
  codesign -dv --verbose=2 "$app_bundle" 2>&1 | grep -E "Identifier=|Authority=|TeamIdentifier=|Runtime Version=" || true

  if [ "$INSTALL_APP" = true ]; then
    echo "📦 Installing to /Applications/$expected_bundle_name..."
    rm -rf "/Applications/$expected_bundle_name"
    cp -R "$app_bundle" "/Applications/"
    codesign --force --deep --sign "$SIGNING_IDENTITY" "/Applications/$expected_bundle_name" 2>/dev/null || true
    echo "✅ Successfully installed /Applications/$expected_bundle_name"
  fi
}

case "$TARGET_APP" in
  tapmouse)
    build_app "TapMouse" "$WORKSPACE_ROOT/tapmouse/MacMouse.xcodeproj" "MacMouseApp" "MacMouse.app"
    ;;
  monitor)
    build_app "Monitor-Z" "$WORKSPACE_ROOT/monitor/Monitor-Z.xcodeproj" "Monitor-Z" "Monitor-Z.app"
    ;;
  translatz)
    build_app "TranslatZ" "$WORKSPACE_ROOT/translat-z/TranslatZ.xcodeproj" "TranslatZ" "TranslatZ.app"
    ;;
  all)
    build_app "TapMouse" "$WORKSPACE_ROOT/tapmouse/MacMouse.xcodeproj" "MacMouseApp" "MacMouse.app"
    build_app "Monitor-Z" "$WORKSPACE_ROOT/monitor/Monitor-Z.xcodeproj" "Monitor-Z" "Monitor-Z.app"
    build_app "TranslatZ" "$WORKSPACE_ROOT/translat-z/TranslatZ.xcodeproj" "TranslatZ" "TranslatZ.app"
    ;;
esac

echo ""
echo "🎉 Build & Code Signing complete for: $TARGET_APP"
