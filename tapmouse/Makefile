# TapMouse Makefile: target chung (format, lint, build, run, generate, clean, hooks) ở ../shared/make/app.mk.

APP := TapMouse
LINT_FORMAT_CHECK := 1
EXTRA_BUILD_TARGETS := build-checks

include ../shared/make/app.mk

# loop-watch bắn process tree vượt 1 GB RSS: xcodebuild song song chết với exit 124.
# -jobs 1 áp cho mọi lời gọi (build, test, coverage, build-for-testing) qua biến của app.mk.
XCODEBUILD := $(XCODEBUILD) -jobs 1

# Thêm/xóa file nguồn phải tạo lại .xcodeproj: thêm thư mục và file Swift vào điều kiện của project.pbxproj
# (app.mk chỉ so với project.yml nên project cũ sẽ không thấy file mới).
$(PROJECT)/project.pbxproj: $(shell find Sources Tests \( -name '*.swift' -o -type d \) 2>/dev/null)

.PHONY: test test-fast check build-checks coverage lint-strict

# pipefail: không để `| tail` nuốt exit code của xcodebuild (test fail vẫn phải làm make fail).
test-fast: project ## Run TapMouseCoreChecks diagnostics (luôn build gia tăng, không chạy binary cũ)
	@set -e; set -o pipefail; \
	$(XCODEBUILD) build -scheme TapMouseCoreChecks 2>&1 | tail -3; \
	TARGET_DIR=$$($(XCODEBUILD) -scheme TapMouseCoreChecks -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	echo "🧪 Running TapMouseCoreChecks..."; \
	"$$TARGET_DIR/TapMouseCoreChecks"

test: build ## Run TapMouseCoreChecks + full XCTest suite
	@set -e; set -o pipefail; \
	TARGET_DIR=$$($(XCODEBUILD) -scheme TapMouseCoreChecks -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	echo "🧪 Running TapMouseCoreChecks..."; \
	"$$TARGET_DIR/TapMouseCoreChecks"; \
	echo "🧪 Running XCTest (TapMouseCoreTests)..."; \
	$(XCODEBUILD) test -scheme TapMouseCoreTests -destination 'platform=macOS' 2>&1 | tail -25; \
	echo "🧪 Running XCTest (TapMouseAppTests)..."; \
	$(XCODEBUILD) test -scheme TapMouseAppTests -destination 'platform=macOS' 2>&1 | tail -25

# Kết quả coverage ghi vào đường dẫn riêng theo PID nên không cần xoá bundle cũ.
coverage: project ## Run XCTest with code coverage and print per-file report
	@set -e; set -o pipefail; \
	RESULT="$${TMPDIR:-/tmp}/tapmouse-coverage-$$$$"; \
	$(XCODEBUILD) test -scheme TapMouseCoreTests -destination 'platform=macOS' -enableCodeCoverage YES -resultBundlePath "$$RESULT-core.xcresult" 2>&1 | tail -3; \
	$(XCODEBUILD) test -scheme TapMouseAppTests -destination 'platform=macOS' -enableCodeCoverage YES -resultBundlePath "$$RESULT-app.xcresult" 2>&1 | tail -3; \
	for r in core app; do echo "== $$r"; xcrun xccov view --report --only-targets "$$RESULT-$$r.xcresult"; done; \
	for r in core app; do \
		echo "== per-file $$r"; \
		xcrun xccov view --report "$$RESULT-$$r.xcresult" | awk '/\.swift/ {print}' | sort -k2 -n | head -60; \
	done

check: format-check lint-strict test ## Run format-check, strict lint, and full test suite

# `make lint` của app.mk không fail khi SwiftLint báo lỗi (lệnh trong recipe `if` không dừng);
# lint-strict dừng ở lỗi và cả cảnh báo (--strict) — giống monitor/seek/translat-z.
lint-strict: format-check ## SwiftFormat check + SwiftLint, fails on lint errors
	@set -e; if [ -n "$(SWIFTLINT)" ]; then $(SWIFTLINT) lint --quiet --strict; else echo "SwiftLint not installed"; exit 1; fi

build-checks:
	@set -e; set -o pipefail; \
	echo "\033[1;34m🛠️ Building TapMouseCoreChecks...\033[0m"; \
	$(XCODEBUILD) build -scheme TapMouseCoreChecks 2>&1 | tail -3; \
	echo "\033[1;34m🛠️ Building TapMouseCoreTests...\033[0m"; \
	$(XCODEBUILD) build-for-testing -scheme TapMouseCoreTests 2>&1 | tail -3; \
	echo "\033[1;34m🛠️ Building TapMouseAppTests...\033[0m"; \
	$(XCODEBUILD) build-for-testing -scheme TapMouseAppTests 2>&1 | tail -3
