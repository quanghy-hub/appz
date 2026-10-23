# TapMouse Makefile: target chung (format, lint, build, run, generate, clean, hooks) ở ../shared/make/app.mk.

APP := TapMouse
LINT_FORMAT_CHECK := 1
EXTRA_BUILD_TARGETS := build-checks

include ../shared/make/app.mk

.PHONY: test test-fast check build-checks

test-fast: project ## Run TapMouseCoreChecks diagnostics (<0.1s feedback)
	@TARGET_DIR=$$($(XCODEBUILD) -scheme TapMouseCoreChecks -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	if [ ! -f "$$TARGET_DIR/TapMouseCoreChecks" ]; then \
		echo "⚙️ Building TapMouseCoreChecks first..."; \
		$(XCODEBUILD) build -scheme TapMouseCoreChecks; \
	fi; \
	echo "🧪 Running TapMouseCoreChecks..."; \
	"$$TARGET_DIR/TapMouseCoreChecks"

test: build ## Run TapMouseCoreChecks + full XCTest suite
	@TARGET_DIR=$$($(XCODEBUILD) -scheme TapMouseCoreChecks -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	echo "🧪 Running TapMouseCoreChecks..."; \
	"$$TARGET_DIR/TapMouseCoreChecks"; \
	echo "🧪 Running XCTest (TapMouseCoreTests)..."; \
	$(XCODEBUILD) test -scheme TapMouseCoreTests -destination 'platform=macOS' 2>&1 | tail -25

check: format lint test ## Run format, lint, and full test suite

build-checks:
	@echo "\033[1;34m🛠️ Building TapMouseCoreChecks...\033[0m"
	@$(XCODEBUILD) build -scheme TapMouseCoreChecks 2>&1 | tail -3
	@echo "\033[1;34m🛠️ Building TapMouseCoreTests...\033[0m"
	@$(XCODEBUILD) build-for-testing -scheme TapMouseCoreTests 2>&1 | tail -3
