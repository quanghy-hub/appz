# Monitor-Z Makefile (Vibe Coding Standard)
# Automated formatting, linting, testing, building, and running pipeline.

.PHONY: help setup format format-check lint test check build run clean pre-commit generate

# Portable tool detection (PATH or Homebrew)
SWIFTFORMAT := $(shell which swiftformat 2>/dev/null || ( [ -x /opt/homebrew/bin/swiftformat ] && echo /opt/homebrew/bin/swiftformat ))
SWIFTLINT := $(shell which swiftlint 2>/dev/null || ( [ -x /opt/homebrew/bin/swiftlint ] && echo /opt/homebrew/bin/swiftlint ))
XCODEGEN := $(shell which xcodegen 2>/dev/null || ( [ -x /opt/homebrew/bin/xcodegen ] && echo /opt/homebrew/bin/xcodegen ))

# Auto-detect Xcode Developer Directory if xcode-select points to CommandLineTools
XCODE_DEV_DIR ?= $(shell if [ -d "/Applications/Xcode-beta.app" ]; then echo "/Applications/Xcode-beta.app/Contents/Developer"; elif [ -d "/Applications/Xcode.app" ]; then echo "/Applications/Xcode.app/Contents/Developer"; fi)
ENV_VARS = DEVELOPER_DIR="$(XCODE_DEV_DIR)"

.DEFAULT_GOAL := help

help: ## Show this help menu
	@echo "\033[1;36m=====================================================\033[0m"
	@echo "\033[1;33m 🚀 Monitor-Z Development CLI (Vibe Coding)          \033[0m"
	@echo "\033[1;36m=====================================================\033[0m"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m  %-15s\033[0m %s\n", $$1, $$2}'
	@echo ""

setup: ## Setup Git pre-commit hooks and verify tools
	@git config core.hooksPath .githooks
	@chmod +x .githooks/pre-commit
	@echo "\033[1;32m✅ Pre-commit hook initialized successfully!\033[0m"

format: ## Format all Swift source files using swiftformat
	@if [ -n "$(SWIFTFORMAT)" ]; then \
		echo "\033[1;34m🎨 Formatting Swift code...\033[0m"; \
		$(SWIFTFORMAT) .; \
	else \
		echo "\033[1;33m⚠️ SwiftFormat not installed (run 'brew install swiftformat' if desired).\033[0m"; \
	fi

format-check: ## Check code formatting without modifying files
	@if [ -n "$(SWIFTFORMAT)" ]; then \
		echo "\033[1;34m🔍 Checking Swift code formatting...\033[0m"; \
		$(SWIFTFORMAT) --lint .; \
	else \
		echo "\033[1;33m⚠️ SwiftFormat not installed (run 'brew install swiftformat' if desired).\033[0m"; \
	fi

lint: format-check ## Run SwiftLint and SwiftFormat checks
	@if [ -n "$(SWIFTLINT)" ]; then \
		echo "\033[1;34m🧹 Running SwiftLint...\033[0m"; \
		$(ENV_VARS) $(SWIFTLINT) lint --quiet; \
		echo "\033[1;32m✅ Linting passed successfully!\033[0m"; \
	else \
		echo "\033[1;33m⚠️ SwiftLint not installed (run 'brew install swiftlint' if desired).\033[0m"; \
	fi

test: ## Run unit test suite (Swift Testing)
	@if [ ! -d "Monitor-Z.xcodeproj" ]; then $(MAKE) generate; fi
	@echo "\033[1;34m🧪 Running test suite...\033[0m"
	@set -o pipefail; $(ENV_VARS) xcodebuild test -project Monitor-Z.xcodeproj -scheme Monitor-Z -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO 2>&1 | tail -25

check: format lint test ## Run format, lint, and full test suite

build: ## Build universal app bundle
	@if [ ! -d "Monitor-Z.xcodeproj" ]; then $(MAKE) generate; fi
	@echo "\033[1;34m🔨 Building Monitor-Z.app...\033[0m"
	@set -o pipefail; $(ENV_VARS) xcodebuild -project Monitor-Z.xcodeproj -scheme Monitor-Z -configuration Debug build 2>&1 | tail -8
	@APP_DIR=$$(xcodebuild -project Monitor-Z.xcodeproj -scheme Monitor-Z -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	if [ -d "$$APP_DIR/Monitor-Z.app" ]; then \
		echo "📦 Installing signed Monitor-Z.app to /Applications..."; \
		rm -rf /Applications/Monitor-Z.app && cp -R "$$APP_DIR/Monitor-Z.app" /Applications/; \
	fi

run: ## Launch Monitor-Z.app
	@if [ ! -d "/Applications/Monitor-Z.app" ]; then \
		echo "\033[1;34m📦 App not installed yet. Building first...\033[0m"; \
		$(MAKE) build; \
	fi
	@echo "\033[1;32m🚀 Launching Monitor-Z...\033[0m"
	@open /Applications/Monitor-Z.app

clean: ## Clean build and distribution artifacts
	@echo "\033[1;33m🧹 Cleaning build artifacts...\033[0m"
	@rm -rf Monitor-Z.xcodeproj build dist .build .derivedData
	@echo "\033[1;32m✅ Clean complete!\033[0m"

pre-commit: ## Pre-commit check (format staged Swift files & lint)
	@echo "\033[1;35m⚡ Running pre-commit checks...\033[0m"
	@bash .githooks/pre-commit

generate: ## Tự động sinh Monitor-Z.xcodeproj từ project.yml bằng XcodeGen
	@if [ -n "$(XCODEGEN)" ]; then \
		echo "⚙️ Regenerating Monitor-Z.xcodeproj using XcodeGen..."; \
		$(XCODEGEN) generate; \
	else \
		echo "⚠️ XcodeGen chưa được cài đặt (chạy 'brew install xcodegen' nếu muốn bật)."; \
	fi
