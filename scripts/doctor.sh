#!/usr/bin/env bash
#
# `make doctor` implementation: report the local Appz toolchain against the pinned versions.
#
# Exit status is 0 by default so the target is safe to run anywhere (including a machine that is
# only going to edit docs); `scripts/doctor.sh --strict` (or `make doctor STRICT=1`) exits 1 when a
# required tool is missing or drifts from its pin, which is what a CI preflight would use.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

strict=0
case "${1:-}" in
    --strict) strict=1 ;;
esac

missing=()
drift=()

version_of() {
    case "$1" in
        xcodegen) xcodegen --version 2>/dev/null | tr -dc '0-9.' ;;
        swiftlint) swiftlint version 2>/dev/null | tr -dc '0-9.' ;;
        swiftformat) swiftformat --version 2>/dev/null | tr -dc '0-9.' ;;
        fd) fd --version 2>/dev/null | awk '{print $2}' ;;
        *) echo "" ;;
    esac
}

pin_of() {
    case "$1" in
        xcodegen) echo "${XCODEGEN_VERSION:-}" ;;
        swiftlint) echo "${SWIFTLINT_VERSION:-}" ;;
        swiftformat) echo "${SWIFTFORMAT_VERSION:-}" ;;
        fd) echo "${FD_VERSION:-}" ;;
        *) echo "" ;;
    esac
}

hint_of() {
    case "$1" in
        xcodegen) echo "brew install xcodegen" ;;
        swiftlint) echo "brew install swiftlint" ;;
        swiftformat) echo "brew install swiftformat" ;;
        fd) echo "brew install fd" ;;
        *) echo "see CONTRIBUTING.md" ;;
    esac
}

echo "🩺 Appz toolchain doctor ($ROOT)"
echo

echo "== pinned tools =="
for tool in xcodegen swiftlint swiftformat fd; do
    pin="$(pin_of "$tool")"
    if ! command -v "$tool" >/dev/null 2>&1; then
        printf '  ❌ %-12s MISSING      (pin %s) → %s\n' "$tool" "${pin:-none}" "$(hint_of "$tool")"
        missing+=("$tool")
        continue
    fi
    have="$(version_of "$tool")"
    if [ -n "$pin" ] && [ "$have" != "$pin" ]; then
        printf '  ⚠️  %-12s %s (pin %s)\n' "$tool" "${have:-unknown}" "$pin"
        drift+=("$tool")
    else
        printf '  ✅ %-12s %s\n' "$tool" "${have:-installed}"
    fi
done

echo
echo "== build prerequisites =="
if command -v xcode-select >/dev/null 2>&1; then
    dev_dir="$(xcode-select -p 2>/dev/null)"
    printf '  ✅ %-12s %s\n' "xcode-select" "${dev_dir:-unset}"
    case "$dev_dir" in
        *Xcode*.app/Contents/Developer) ;;
        *) printf '  ⚠️  developer dir is not an Xcode.app bundle; xcodebuild tests may fail (sudo xcode-select -s /Applications/Xcode.app)\n' ;;
    esac
else
    printf '  ❌ %-12s MISSING → install Xcode\n' "xcode-select"
    missing+=("xcode-select")
fi

for tool in swift xcodebuild ruby git; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf '  ✅ %-12s %s\n' "$tool" "$(command -v "$tool")"
    else
        printf '  ❌ %-12s MISSING\n' "$tool"
        missing+=("$tool")
    fi
done

if command -v swift >/dev/null 2>&1; then
    swift_have="$(swift --version 2>/dev/null | awk '/Swift version/ {print $4}' | cut -d- -f1)"
    if [ -f .swift-version ]; then
        swift_pin="$(head -1 .swift-version | tr -dc '0-9.')"
        if [ -n "$swift_pin" ] && [ -n "$swift_have" ]; then
            if [ "${swift_have%.*}" = "${swift_pin%.*}" ] || [ "$swift_have" = "$swift_pin" ]; then
                printf '  ✅ %-12s %s (matches .swift-version %s)\n' "swift" "$swift_have" "$swift_pin"
            else
                printf '  ℹ️  %-12s %s (.swift-version pins %s; newer local Xcode is fine)\n' "swift" "$swift_have" "$swift_pin"
            fi
        fi
    fi
fi

echo
echo "== repository =="
if [ -f "$(git rev-parse --git-path hooks 2>/dev/null)/pre-commit" ] && cmp -s scripts/pre-commit "$(git rev-parse --git-path hooks)/pre-commit" 2>/dev/null; then
    printf '  ✅ %-12s installed\n' "pre-commit"
else
    printf '  ℹ️  %-12s not installed → make hooks\n' "pre-commit"
fi

project_count=$(find . -maxdepth 2 -name project.yml -not -path './.worktrees/*' | wc -l | tr -d ' ')
printf '  ✅ %-12s %s project.yml specs\n' "apps" "$project_count"

echo
if [ "${#missing[@]}" -gt 0 ]; then
    echo "❌ Missing: ${missing[*]}"
elif [ "${#drift[@]}" -gt 0 ]; then
    echo "⚠️  Version drift: ${drift[*]} (pinned in CI; see docs/adr/ADR-0002-toolchain-pinning.md)"
else
    echo "✅ Toolchain looks healthy. Next: make test-all | make coverage-all | make hooks"
fi

if [ "$strict" -eq 1 ] && { [ "${#missing[@]}" -gt 0 ] || [ "${#drift[@]}" -gt 0 ]; }; then
    exit 1
fi
exit 0
