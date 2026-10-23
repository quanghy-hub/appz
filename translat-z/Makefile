# TranslatZ Makefile: target chung (format, lint, build, run, generate, clean, hooks) ở ../shared/make/app.mk.

APP := TranslatZ
LINT_FORMAT_CHECK := 1

include ../shared/make/app.mk

.PHONY: test check

test: project ## Run unit test suite (TranslatZTests via xcodebuild)
	@echo "\033[1;34m🧪 Running TranslatZTests...\033[0m"
	@$(XCODEBUILD) test -scheme TranslatZTests -destination 'platform=macOS'

check: format lint test build ## Run format, lint, tests, and build in sequence
