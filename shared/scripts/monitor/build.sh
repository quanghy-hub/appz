#!/usr/bin/env bash
set -euo pipefail

# Build a universal (arm64 + x86_64) Monitor-Z.app bundle.
# Usage: ./build.sh [--no-launch]

SCHEME="Monitor-Z"
CONFIGURATION="Release"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

# Auto-detect Xcode if CommandLineTools is active
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  if [[ -d "/Applications/Xcode-beta.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
  elif [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  fi
fi

# Auto-detect Apple Development signing identity from keychain
if security find-identity -p codesigning -v 2>/dev/null | grep -q "Apple Development:"; then
  echo "🔑 Using signing identity: Apple Development"
  CODE_SIGN_FLAG="CODE_SIGN_IDENTITY=Apple Development"
else
  echo "⚠️ No Apple Development certificate found, falling back to ad-hoc signing"
  CODE_SIGN_FLAG="CODE_SIGN_IDENTITY=-"
fi

echo "🔨 Building $SCHEME (universal)..."

if [[ ! -d "Monitor-Z.xcodeproj" && -f "project.yml" ]]; then
  xcodegen generate --quiet
fi

xcodebuild -project Monitor-Z.xcodeproj \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -arch arm64 -arch x86_64 \
  ONLY_ACTIVE_ARCH=NO \
  "$CODE_SIGN_FLAG" \
  DEVELOPMENT_TEAM="KB6UUTCAGM" \
  CODE_SIGN_STYLE="Automatic" \
  ENABLE_HARDENED_RUNTIME="YES" \
  CODE_SIGNING_ALLOWED=YES \
  build 2>&1 | tail -5

TARGET_DIR=$(xcodebuild -project Monitor-Z.xcodeproj -scheme "$SCHEME" -configuration "$CONFIGURATION" -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $2}' | head -1)
APP_PATH="$TARGET_DIR/Monitor-Z.app"

if [[ ! -d "$APP_PATH" ]]; then
  APP_PATH=$(find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 5 -name "Monitor-Z.app" -type d 2>/dev/null | head -1)
fi

if [[ -z "$APP_PATH" || ! -d "$APP_PATH" ]]; then
  echo "❌ Build failed: Monitor-Z.app not found"
  exit 1
fi

# If signed with Apple Development, ensure /Applications/Monitor-Z.app is also updated
if [[ -d "/Applications" && -w "/Applications" ]]; then
  rm -rf "/Applications/Monitor-Z.app"
  cp -R "$APP_PATH" /Applications/
  echo "📦 Installed to /Applications/Monitor-Z.app"
fi

echo "✅ Built: $DIST_DIR/Monitor-Z.app"

if [[ "${1:-}" != "--no-launch" ]]; then
  open "$DIST_DIR/Monitor-Z.app"
fi

