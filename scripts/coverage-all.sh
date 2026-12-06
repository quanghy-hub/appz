#!/usr/bin/env bash
#
# `make coverage-all`: collect per-module coverage artifacts under .build/coverage/.
#
# Design notes (see docs/adr/ADR-0001-ci-split-and-hardware-tests.md):
#   * Coverage is informational: the script never fails on a coverage *threshold*. It only exits
#     non-zero when a module's test run itself fails, so a red suite is still reported.
#   * Artifacts per module: `<module>.xcresult` (apps) / SwiftPM's codecov bundle (AppzKit),
#     a plain-text `xcov` report, and the raw build log. CI uploads `.build/coverage` as an artifact.
#   * Schemes are listed explicitly instead of parsed from project.yml: XcodeGen derives them and a
#     silent rename would otherwise turn coverage into a no-op.
#
# Usage: scripts/coverage-all.sh [module ...]      modules: AppzKit monitor seek translat-z tapmouse

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

OUT="$ROOT/.build/coverage"
mkdir -p "$OUT"

modules=("$@")
if [ "${#modules[@]}" -eq 0 ]; then
    modules=(AppzKit monitor seek translat-z tapmouse)
fi

project_name() {
    case "$1" in
        monitor) echo "Monitor-Z" ;;
        seek) echo "Seek" ;;
        translat-z) echo "TranslatZ" ;;
        tapmouse) echo "TapMouse" ;;
        *) echo "" ;;
    esac
}

schemes_of() {
    case "$1" in
        monitor) echo "Monitor-Z" ;;
        seek) echo "Seek" ;;
        translat-z) echo "TranslatZTests" ;;
        tapmouse) echo "TapMouseCoreTests TapMouseAppTests" ;;
        *) echo "" ;;
    esac
}

run_appzkin() {
    local out="$OUT/AppzKit"
    mkdir -p "$out"
    echo "== AppzKit (SwiftPM, --enable-code-coverage)"
    if ! swift test --enable-code-coverage --package-path shared/AppzKit 2>&1 | tee "$out/test.log"; then
        echo "❌ AppzKit coverage run failed"
        return 1
    fi
    local codecov
    codecov="$(swift test --package-path shared/AppzKit --show-codecov-path 2>/dev/null)"
    if [ -n "$codecov" ] && [ -e "$codecov" ]; then
        cp -R "$codecov" "$out/AppzKit-codecov" 2>/dev/null || true
        echo "   artifact: .build/coverage/AppzKit/AppzKit-codecov"
    else
        echo "   ⚠️  SwiftPM did not report a codecov path; test.log only"
    fi
    local profdata
    profdata="$(find shared/AppzKit/.build -name 'default.profdata' -print -quit 2>/dev/null)"
    if [ -n "$profdata" ]; then
        cp "$profdata" "$out/default.profdata" 2>/dev/null || true
        echo "   artifact: .build/coverage/AppzKit/default.profdata"
    fi
    return 0
}

run_app() {
    local module="$1" project scheme result log
    project="$(project_name "$module")"
    if [ -z "$project" ]; then
        echo "❌ unknown module: $module"
        return 1
    fi

    echo "== $module ($project.xcodeproj)"
    if ! "${MAKE:-make}" --no-print-directory -C "$module" generate; then
        echo "❌ $module: project generation failed"
        return 1
    fi

    local status=0
    for scheme in $(schemes_of "$module"); do
        result="$OUT/$module-$scheme.xcresult"
        log="$OUT/$module-$scheme.log"
        rm -rf "$result"
        echo "   scheme $scheme"
        if ! xcodebuild -project "$module/$project.xcodeproj" \
            -scheme "$scheme" \
            -destination 'platform=macOS' \
            -enableCodeCoverage YES \
            -resultBundlePath "$result" \
            CODE_SIGNING_ALLOWED=NO \
            test >"$log" 2>&1; then
            echo "❌ $module/$scheme: tests failed (see .build/coverage/$module-$scheme.log)"
            status=1
            continue
        fi
        # Text reports travel well in CI logs and in artifacts; xcresult stays for xccov users.
        xcrun xccov view --report --only-targets "$result" >"$OUT/$module-$scheme-xccov-targets.txt" 2>/dev/null || true
        xcrun xccov view --report "$result" >"$OUT/$module-$scheme-xccov.txt" 2>/dev/null || true
        echo "   artifact: .build/coverage/$module-$scheme.xcresult"
    done
    return "$status"
}

failed=0
for module in "${modules[@]}"; do
    echo
    if [ "$module" = "AppzKit" ]; then
        run_appzkin || failed=1
    else
        run_app "$module" || failed=1
    fi
done

echo
echo "== coverage artifacts =="
if [ -d "$OUT" ]; then
    ( cd "$OUT" && find . -maxdepth 1 -mindepth 1 | sed 's|^\./|  |' | sort )
fi
echo
if [ "$failed" -ne 0 ]; then
    echo "❌ Coverage collection finished with failing suites (reports still written to .build/coverage)"
    exit 1
fi
echo "✅ Coverage artifacts written to .build/coverage (no threshold is enforced)"
