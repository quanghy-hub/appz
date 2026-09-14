#!/usr/bin/env bash
set -euo pipefail

# Auto-detect Xcode DEVELOPER_DIR if not set
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  if [[ -d "/Applications/Xcode-beta.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
  elif [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  fi
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_DIR"

# Run the Monitor-Z test suite.
# Usage: ./test.sh

echo "🧪 Running Monitor-Z tests..."

if [[ ! -d "Monitor-Z.xcodeproj" && -f "project.yml" ]]; then
  xcodegen generate --quiet
fi

xcodebuild test \
  -project Monitor-Z.xcodeproj \
  -scheme Monitor-Z \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  2>&1 | tail -25

echo "✅ Tests completed"
