# Monitor-Z Makefile: target chung (format, lint, build, run, generate, clean, hooks) ở ../shared/make/app.mk.

APP := Monitor-Z
LINT_FORMAT_CHECK := 1

include ../shared/make/app.mk

.PHONY: test check

test: project ## Run unit test suite (Swift Testing)
	@echo "\033[1;34m🧪 Running test suite...\033[0m"
	@set -o pipefail; $(XCODEBUILD) test -scheme $(APP) -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO 2>&1 | tail -25

check: format lint test ## Run format, lint, and full test suite
