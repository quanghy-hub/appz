#!/usr/bin/env bash
#
# Install the pinned macOS toolchain used by CI.
#
# Usage: scripts/ci/install-tooling.sh [tool ...]      (default: xcodegen swiftlint swiftformat fd)
#
# Pinning strategy (see docs/adr/ADR-0002-toolchain-pinning.md):
#   Homebrew only publishes `@<version>` formulae for a handful of projects, so for each tool we
#   probe `<formula>@<pinned-version>` first and fall back to the unversioned formula. When the
#   fallback drifts from the pin we emit a GitHub annotation / warning instead of failing, because
#   a Homebrew bump must not be able to turn a green PR red on its own. The pin is still
#   authoritative: it keys the CI caches and `make doctor` reports drift.
#
# Env pins (set by the workflow `env:` block and by the root Makefile):
#   XCODEGEN_VERSION SWIFTLINT_VERSION SWIFTFORMAT_VERSION FD_VERSION

set -uo pipefail

TOOLS=("$@")
if [ "${#TOOLS[@]}" -eq 0 ]; then
    TOOLS=(xcodegen swiftlint swiftformat fd)
fi

pin_of() {
    case "$1" in
        xcodegen) echo "${XCODEGEN_VERSION:-}" ;;
        swiftlint) echo "${SWIFTLINT_VERSION:-}" ;;
        swiftformat) echo "${SWIFTFORMAT_VERSION:-}" ;;
        fd) echo "${FD_VERSION:-}" ;;
        *) echo "" ;;
    esac
}

installed_version() {
    case "$1" in
        xcodegen) xcodegen --version 2>/dev/null | tr -dc '0-9.' ;;
        swiftlint) swiftlint version 2>/dev/null | tr -dc '0-9.' ;;
        swiftformat) swiftformat --version 2>/dev/null | tr -dc '0-9.' ;;
        fd) fd --version 2>/dev/null | awk '{print $2}' ;;
        *) echo "" ;;
    esac
}

warn() {
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
        echo "::warning::$*"
    fi
    echo "⚠️  $*" >&2
}

note() {
    echo "== $*"
}

# Versioned Homebrew formula exists? (`brew info` exits non-zero when the formula is unknown.)
has_versioned_formula() {
    brew info --json=v2 "$1" >/dev/null 2>&1
}

install_tool() {
    local tool="$1" pin formula have
    formula="$tool"
    pin="$(pin_of "$tool")"
    note "$tool (pinned: ${pin:-<no pin in env>})"

    if [ -n "$pin" ] && has_versioned_formula "$tool@$pin"; then
        formula="$tool@$pin"
        note "  using versioned formula $formula"
    elif [ -n "$pin" ]; then
        note "  no Homebrew formula $tool@$pin; installing $tool and verifying the pin"
    fi

    if command -v "$tool" >/dev/null 2>&1; then
        have="$(installed_version "$tool")"
        if [ -z "$pin" ] || [ "$have" = "$pin" ]; then
            note "  already installed ($have)"
            return 0
        fi
        note "  installed $have != pin $pin; reinstalling $formula"
    fi

    if ! brew install "$formula"; then
        # Already-installed formula without a matching version: nothing better to do locally.
        if command -v "$tool" >/dev/null 2>&1; then
            have="$(installed_version "$tool")"
            warn "$tool is installed at $have but $pin is pinned; continuing with $have"
            return 0
        fi
        echo "❌ Could not install $formula" >&2
        return 1
    fi

    have="$(installed_version "$tool")"
    if [ -z "$have" ]; then
        echo "❌ $tool installed but not on PATH" >&2
        return 1
    fi
    if [ -n "$pin" ] && [ "$have" != "$pin" ]; then
        warn "$tool resolved to $have, pin says $pin; continuing (see docs/adr/ADR-0002-toolchain-pinning.md)"
    fi
    note "  installed $have"
    return 0
}

status=0
for tool in "${TOOLS[@]}"; do
    install_tool "$tool" || status=1
done

echo
echo "== resolved toolchain =="
for tool in "${TOOLS[@]}"; do
    printf '%-12s %s\n' "$tool" "$(command -v "$tool" >/dev/null 2>&1 && installed_version "$tool" || echo MISSING)"
done

exit "$status"
