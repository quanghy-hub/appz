# Appz Monorepo Root Makefile
#
# Fan-out targets over the four apps + shared/AppzKit. Everything here must stay
# app-agnostic: app-specific targets live in <app>/Makefile (see shared/make/app.mk).
#
# CI entry points (see .github/workflows + docs/adr/ADR-0001-ci-split-and-hardware-tests.md):
#   static       -> make lint-all
#   unit         -> swift test --package-path shared/AppzKit, make -C <app> test
#   integration  -> make -C tapmouse test   (hardware/TCC dependent, non-blocking today)
#   sanitizers   -> make tsan
#   coverage     -> make coverage-all

SHELL := /bin/bash

.DEFAULT_GOAL := help

APPS := monitor tapmouse translat-z seek
HEADLESS_APPS := monitor translat-z seek
INTEGRATION_APPS := tapmouse
COVERAGE_MODULES ?=

# Pinned toolchain. `make doctor` compares the installed versions against these pins and
# reports drift; CI installs the same versions (see scripts/ci/install-tooling.sh).
# Keep in sync with the `env:` block of .github/workflows/*.yml
# and docs/adr/ADR-0002-toolchain-pinning.md.
XCODEGEN_VERSION ?= 2.49.0
SWIFTLINT_VERSION ?= 0.65.1
SWIFTFORMAT_VERSION ?= 0.64.7
FD_VERSION ?= 10.5.2
SWIFT_VERSION ?= 6.0

export XCODEGEN_VERSION SWIFTLINT_VERSION SWIFTFORMAT_VERSION FD_VERSION SWIFT_VERSION

TOOLS := xcodegen swiftlint swiftformat fd

.PHONY: help build-all test-all coverage-all clean-all generate-all format-all lint-all \
        doctor hooks hooks-check tsan ci-static ci-unit ci-integration

help: ## Show this help
	@echo "⚡ Appz Monorepo Commands:"
	@grep -hE '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

doctor: ## Check the local toolchain (versions vs pins, xcode-select, missing tools)
	@scripts/doctor.sh $(if $(STRICT),--strict,)

hooks: ## Install scripts/pre-commit as .git/hooks/pre-commit (no external framework)
	@hook_dir="$$(git rev-parse --git-path hooks)"; \
	mkdir -p "$$hook_dir"; \
	install -m 755 scripts/pre-commit "$$hook_dir/pre-commit"; \
	echo "\033[1;32m✅ Installed $$hook_dir/pre-commit\033[0m"; \
	echo "   Bypass a single commit with: git commit --no-verify"

hooks-check: ## Verify the installed pre-commit hook matches scripts/pre-commit
	@hook_dir="$$(git rev-parse --git-path hooks)"; \
	if diff -q scripts/pre-commit "$$hook_dir/pre-commit" >/dev/null 2>&1; then \
		echo "\033[1;32m✅ pre-commit hook is up to date\033[0m"; \
	else \
		echo "\033[1;33m⚠️ pre-commit hook is missing or stale (run 'make hooks')\033[0m"; \
		exit 1; \
	fi

format-all: ## Format AppzKit and all apps with SwiftFormat
	@cd shared/AppzKit && swiftformat .
	@for app in $(APPS); do $(MAKE) --no-print-directory -C $$app format || exit 1; done

lint-all: ## Check formatting and SwiftLint for AppzKit and all apps (fails on any finding)
	@echo "🔍 Linting AppzKit..."
	@cd shared/AppzKit && swiftformat --lint . && swiftlint lint --quiet --strict
	@for app in $(APPS); do echo "🔍 Linting $$app..."; (cd $$app && swiftformat --lint . && swiftlint lint --quiet --strict) || exit 1; done
	@echo "\033[1;32m✅ No lint or format findings.\033[0m"

generate-all: ## Generate all .xcodeproj from project.yml
	@for app in $(APPS); do $(MAKE) --no-print-directory -C $$app generate || exit 1; done

build-all: generate-all ## Build all apps
	@for app in $(APPS); do $(MAKE) --no-print-directory -C $$app build || exit 1; done

# Runs every suite even when an earlier one fails, then exits non-zero at the end so CI still
# gates on the result. tapmouse's full XCTest suite is the slow one (~10 min, boots the real
# app); `make -C tapmouse test-fast` is the sub-second CoreChecks equivalent.
test-all: ## Run every test suite, print a pass/fail summary, exit non-zero at the end
	@results=""; failed=0; \
	printf '\033[1;34m🧪 Testing AppzKit (SwiftPM)\033[0m\n'; \
	if swift test --package-path shared/AppzKit; then results="$${results}  ✅ AppzKit\n"; else results="$${results}  ❌ AppzKit\n"; failed=1; fi; \
	for app in $(APPS); do \
		printf '\033[1;34m🧪 Testing %s\033[0m\n' "$$app"; \
		if $(MAKE) --no-print-directory -C $$app test; then results="$${results}  ✅ $$app\n"; else results="$${results}  ❌ $$app\n"; failed=1; fi; \
	done; \
	printf '\n\033[1;36m== test summary ==\033[0m\n'; \
	printf "$$results"; \
	if [ "$$failed" -ne 0 ]; then printf '\033[1;31m❌ Some suites failed (see logs above)\033[0m\n'; exit 1; fi; \
	printf '\033[1;32m✅ All suites passed\033[0m\n'

coverage-all: ## Collect per-module coverage artifacts under .build/coverage (informational)
	@scripts/coverage-all.sh $(COVERAGE_MODULES)

tsan: ## Run AppzKit tests under ThreadSanitizer (same command as the CI sanitizers job)
	@echo "🧵 swift test --sanitize=thread (shared/AppzKit)"
	@swift test --sanitize=thread --package-path shared/AppzKit

clean-all: ## Clean all build artifacts, generated projects and coverage output
	@for app in $(APPS); do $(MAKE) --no-print-directory -C $$app clean || exit 1; done
	@rm -rf .build
