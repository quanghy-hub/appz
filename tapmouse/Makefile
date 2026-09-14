# Makefile for tapmouse (Swift Vibe Coding Workflow)

.PHONY: help format lint check setup-hooks build test test-fast run clean generate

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

XCODEBUILD := xcodebuild -project MacMouse.xcodeproj

help: ## Hiển thị hướng dẫn sử dụng Makefile này
	@echo "\033[1;34m⚡ tapmouse Developer Commands (Vibe Coding Edition)\033[0m"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}'
	@echo ""

format: ## Tự động định dạng toàn bộ code Swift trong dự án
	@if [ -n "$(SWIFTFORMAT)" ]; then \
		echo "🎨 Running SwiftFormat..."; \
		$(SWIFTFORMAT) . --config .swiftformat; \
	else \
		echo "⚠️ SwiftFormat chưa được cài đặt (chạy 'brew install swiftformat' nếu muốn bật)."; \
	fi

lint: ## Kiểm tra linting mã nguồn Swift
	@if [ -n "$(SWIFTLINT)" ]; then \
		echo "🔍 Running SwiftLint..."; \
		$(SWIFTLINT) lint --config .swiftlint.yml; \
	else \
		echo "⚠️ SwiftLint chưa được cài đặt (chạy 'brew install swiftlint' nếu muốn bật)."; \
	fi

check: format lint test ## Tự động format, lint và chạy unit tests

setup-hooks: ## Kích hoạt Git Pre-commit Hook tự động
	@echo "⚙️ Configuring git core.hooksPath..."
	@git config core.hooksPath .githooks
	@chmod +x .githooks/pre-commit
	@echo "✅ Pre-commit hook initialized successfully!"

build: ## Build ứng dụng MacMouseApp & bộ kiểm tra MacMouseCoreChecks
	@if [ ! -d "MacMouse.xcodeproj" ]; then $(MAKE) generate; fi
	@echo "🛠️ Building MacMouseApp..."
	@$(XCODEBUILD) build -scheme MacMouseApp
	@APP_DIR=$$($(XCODEBUILD) -scheme MacMouseApp -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	if [ -d "$$APP_DIR/MacMouse.app" ]; then \
		echo "📦 Installing signed MacMouse.app to /Applications..."; \
		rm -rf /Applications/MacMouse.app && cp -R "$$APP_DIR/MacMouse.app" /Applications/; \
	fi
	@echo "🛠️ Building MacMouseCoreChecks..."
	@$(XCODEBUILD) build -scheme MacMouseCoreChecks
	@echo "🛠️ Building MacMouseCoreTests..."
	@$(XCODEBUILD) build-for-testing -scheme MacMouseCoreTests

test-fast: ## Chạy siêu tốc MacMouseCoreChecks (<0.1s feedback)
	@if [ ! -d "MacMouse.xcodeproj" ]; then $(MAKE) generate; fi
	@TARGET_DIR=$$($(XCODEBUILD) -scheme MacMouseCoreChecks -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	if [ ! -f "$$TARGET_DIR/MacMouseCoreChecks" ]; then \
		echo "⚙️ Building MacMouseCoreChecks first..."; \
		$(XCODEBUILD) build -scheme MacMouseCoreChecks; \
	fi; \
	echo "🧪 Running MacMouseCoreChecks..."; \
	"$$TARGET_DIR/MacMouseCoreChecks"

test: build ## Chạy bộ kiểm tra MacMouseCoreChecks + XCTest
	@if [ ! -d "MacMouse.xcodeproj" ]; then $(MAKE) generate; fi
	@TARGET_DIR=$$($(XCODEBUILD) -scheme MacMouseCoreChecks -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	echo "🧪 Running MacMouseCoreChecks..."; \
	"$$TARGET_DIR/MacMouseCoreChecks"; \
	echo "🧪 Running XCTest (MacMouseCoreTests)..."; \
	$(XCODEBUILD) test -scheme MacMouseCoreTests -destination 'platform=macOS' 2>&1 | xcpretty || $(XCODEBUILD) test -scheme MacMouseCoreTests -destination 'platform=macOS'

run: ## Khởi chạy MacMouse.app từ bản build Debug
	@if [ -d "/Applications/MacMouse.app" ]; then \
		echo "🚀 Launching /Applications/MacMouse.app..."; \
		open "/Applications/MacMouse.app"; \
	else \
		if [ ! -d "MacMouse.xcodeproj" ]; then $(MAKE) generate; fi; \
		APP_DIR=$$($(XCODEBUILD) -scheme MacMouseApp -configuration Debug -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
		if [ ! -d "$$APP_DIR/MacMouse.app" ]; then \
			echo "⚙️ Building MacMouseApp first..."; \
			$(XCODEBUILD) build -scheme MacMouseApp; \
		fi; \
		echo "🚀 Launching MacMouse..."; \
		open "$$APP_DIR/MacMouse.app"; \
	fi

clean: ## Dọn dẹp cache build và project sinh ra
	@echo "🧹 Cleaning build artifacts..."
	@rm -rf MacMouse.xcodeproj .derivedData .build
	@echo "✅ Clean complete!"

generate: ## Tự động sinh MacMouse.xcodeproj từ project.yml bằng XcodeGen
	@if [ -n "$(XCODEGEN)" ]; then \
		echo "⚙️ Regenerating MacMouse.xcodeproj using XcodeGen..."; \
		$(XCODEGEN) generate; \
	else \
		echo "⚠️ XcodeGen chưa được cài đặt (chạy 'brew install xcodegen' nếu muốn bật)."; \
	fi

