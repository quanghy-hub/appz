# TranslatZ Makefile (Swift Vibe Coding Workflow)
# Automated formatting, linting, testing, building, and running pipeline.

.PHONY: help format lint check build test run clean install-hooks generate

# Default target
.DEFAULT_GOAL := help

# Path to binaries (portable: prefer PATH, fallback to Homebrew)
SWIFTFORMAT := $(shell which swiftformat 2>/dev/null || ( [ -x /opt/homebrew/bin/swiftformat ] && echo /opt/homebrew/bin/swiftformat ))
SWIFTLINT := $(shell which swiftlint 2>/dev/null || ( [ -x /opt/homebrew/bin/swiftlint ] && echo /opt/homebrew/bin/swiftlint ))
XCODEGEN := $(shell which xcodegen 2>/dev/null || ( [ -x /opt/homebrew/bin/xcodegen ] && echo /opt/homebrew/bin/xcodegen ))

# Auto-detect Xcode DEVELOPER_DIR for SwiftLint & xcodebuild compatibility
ifneq ($(wildcard /Applications/Xcode-beta.app/Contents/Developer),)
    export DEVELOPER_DIR ?= /Applications/Xcode-beta.app/Contents/Developer
else ifneq ($(wildcard /Applications/Xcode.app/Contents/Developer),)
    export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
endif

XCODEBUILD := xcodebuild -project TranslatZ.xcodeproj

help: ## Show this help menu
	@echo "\033[1;36m=====================================================\033[0m"
	@echo "\033[1;33m 🚀 TranslatZ Development CLI (Vibe Coding)          \033[0m"
	@echo "\033[1;36m=====================================================\033[0m"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m  %-15s\033[0m %s\n", $$1, $$2}'
	@echo ""

format: ## Format all Swift source files using swiftformat
	@if [ -n "$(SWIFTFORMAT)" ]; then \
		echo "\033[1;34m🎨 Formatting Swift code...\033[0m"; \
		$(SWIFTFORMAT) .; \
	else \
		echo "\033[1;33m⚠️ SwiftFormat not installed (run 'brew install swiftformat' if desired).\033[0m"; \
	fi

lint: ## Run SwiftLint checks
	@if [ -n "$(SWIFTLINT)" ]; then \
		echo "\033[1;34m🧹 Running SwiftLint...\033[0m"; \
		$(SWIFTLINT) lint --quiet; \
		echo "\033[1;32m✅ Linting passed successfully!\033[0m"; \
	else \
		echo "\033[1;33m⚠️ SwiftLint not installed (run 'brew install swiftlint' if desired).\033[0m"; \
	fi

build: ## Build TranslatZ.app with xcodebuild
	@if [ ! -d "TranslatZ.xcodeproj" ]; then $(MAKE) generate; fi
	@echo "\033[1;34m🛠️ Building TranslatZ.app...\033[0m"
	@$(XCODEBUILD) build -scheme TranslatZ
	@APP_DIR=$$($(XCODEBUILD) -scheme TranslatZ -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	if [ -d "$$APP_DIR/TranslatZ.app" ]; then \
		echo "📦 Installing signed TranslatZ.app to /Applications..."; \
		rm -rf /Applications/TranslatZ.app && cp -R "$$APP_DIR/TranslatZ.app" /Applications/; \
	fi

test: ## Run unit test suite (TranslatZTests via xcodebuild)
	@if [ ! -d "TranslatZ.xcodeproj" ]; then $(MAKE) generate; fi
	@echo "\033[1;34m🧪 Running TranslatZTests...\033[0m"
	@$(XCODEBUILD) test -scheme TranslatZTests -destination 'platform=macOS'

run: ## Launch TranslatZ app
	@if [ -d "/Applications/TranslatZ.app" ]; then \
		echo "\033[1;32m🚀 Launching /Applications/TranslatZ.app...\033[0m"; \
		open "/Applications/TranslatZ.app"; \
	else \
		if [ ! -d "TranslatZ.xcodeproj" ]; then $(MAKE) generate; fi; \
		APP_DIR=$$($(XCODEBUILD) -scheme TranslatZ -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
		if [ ! -d "$$APP_DIR/TranslatZ.app" ]; then \
			echo "⚙️ Building TranslatZ first..."; \
			$(XCODEBUILD) build -scheme TranslatZ; \
		fi; \
		echo "\033[1;32m🚀 Launching TranslatZ...\033[0m"; \
		open "$$APP_DIR/TranslatZ.app"; \
	fi

check: format lint test build ## Run format, lint, tests, and build in sequence

generate: ## Regenerate Xcode project using XcodeGen
	@if [ -n "$(XCODEGEN)" ]; then \
		echo "⚙️ Regenerating TranslatZ.xcodeproj using XcodeGen..."; \
		$(XCODEGEN) generate; \
	else \
		echo "\033[1;33m⚠️ XcodeGen not installed (run 'brew install xcodegen' if desired).\033[0m"; \
	fi

install-hooks: ## Install Git pre-commit hooks
	@git config core.hooksPath .githooks
	@chmod +x .githooks/pre-commit
	@echo "\033[1;32m✅ Git pre-commit hook installed successfully!\033[0m"

clean: ## Clean build artifacts and caches
	@echo "\033[1;33m🧹 Cleaning build artifacts...\033[0m"
	@rm -rf .build build build_xcode TranslatZ.xcodeproj .derivedData
	@echo "\033[1;32m✅ Clean complete!\033[0m"
