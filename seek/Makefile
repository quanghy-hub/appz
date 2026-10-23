# Seek Makefile: target chung (format, lint, build, run, generate, clean) ở ../shared/make/app.mk.

APP := Seek
LINT_FORMAT_CHECK := 1

include ../shared/make/app.mk

.PHONY: test check

test: project ## Run unit test suite (SeekTests via xcodebuild)
	@echo "\033[1;34m🧪 Running SeekTests...\033[0m"
	@$(XCODEBUILD) test -scheme SeekTests -destination 'platform=macOS'

check: format lint test build ## Run format, lint, tests, and build in sequence
