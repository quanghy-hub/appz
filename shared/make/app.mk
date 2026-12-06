# Appz shared Makefile: target chung cho mọi app (format, lint, build, install, run, generate, clean, git hooks).
# Makefile của app đặt các biến dưới đây rồi `include ../shared/make/app.mk`, sau đó tự khai báo `test`, `check`
# và các target riêng.
#
#   APP                  Tên scheme và sản phẩm (APP.xcodeproj, APP.app), ví dụ Seek, Monitor-Z. Bắt buộc.
#   LINT_FORMAT_CHECK    1 = `lint` chạy kèm `format-check`. Mặc định 0.
#   EXTRA_BUILD_TARGETS  Các target chạy sau khi build và cài app. Phải đặt trước khi include.
#   CONFIGURATION        Cấu hình dùng khi build/install. Mặc định Release (tối ưu, không kèm debug dylib);
#                        `make build CONFIGURATION=Debug` khi cần gỡ lỗi.
#   INSTALL_DIR          Thư mục đích của `install` (và của `run`). Mặc định /Applications.

ifndef APP
$(error APP must be set before including shared/make/app.mk)
endif

LINT_FORMAT_CHECK ?= 0
EXTRA_BUILD_TARGETS ?=
CONFIGURATION ?= Release
# `build` chỉ build; chỉ `install` mới copy sản phẩm ra khỏi DerivedData.
INSTALL_DIR ?= /Applications

# Portable tool detection (PATH or Homebrew)
SWIFTFORMAT := $(shell which swiftformat 2>/dev/null || ( [ -x /opt/homebrew/bin/swiftformat ] && echo /opt/homebrew/bin/swiftformat ))
SWIFTLINT := $(shell which swiftlint 2>/dev/null || ( [ -x /opt/homebrew/bin/swiftlint ] && echo /opt/homebrew/bin/swiftlint ))
XCODEGEN := $(shell which xcodegen 2>/dev/null || ( [ -x /opt/homebrew/bin/xcodegen ] && echo /opt/homebrew/bin/xcodegen ))

# Auto-detect Xcode DEVELOPER_DIR for SwiftLint & xcodebuild compatibility
ifneq ($(wildcard /Applications/Xcode-beta.app/Contents/Developer),)
    export DEVELOPER_DIR ?= /Applications/Xcode-beta.app/Contents/Developer
else ifneq ($(wildcard /Applications/Xcode.app/Contents/Developer),)
    export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
endif

PROJECT := $(APP).xcodeproj
PROJECT_SPECS := project.yml $(wildcard ../shared/Config/xcodegen-base.yml)
XCODEBUILD := xcodebuild -project $(PROJECT)

.DEFAULT_GOAL := help
.PHONY: help format format-check lint project build build-app install run clean generate setup install-hooks pre-commit

help: ## Show this help menu
	@echo "\033[1;36m=====================================================\033[0m"
	@echo "\033[1;33m 🚀 $(APP) Development CLI (Vibe Coding)\033[0m"
	@echo "\033[1;36m=====================================================\033[0m"
	@grep -h -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m  %-15s\033[0m %s\n", $$1, $$2}'
	@echo ""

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

lint: $(if $(filter 1,$(LINT_FORMAT_CHECK)),format-check) ## Run SwiftLint checks (fails on findings)
	@if [ -n "$(SWIFTLINT)" ]; then \
		echo "\033[1;34m🧹 Running SwiftLint...\033[0m"; \
		$(SWIFTLINT) lint --quiet --strict || exit 1; \
		echo "\033[1;32m✅ Linting passed successfully!\033[0m"; \
	else \
		echo "\033[1;33m⚠️ SwiftLint not installed (run 'brew install swiftlint' if desired).\033[0m"; \
	fi

build: build-app $(EXTRA_BUILD_TARGETS) ## Build the app (does not install)

build-app: project
	@echo "\033[1;34m🔨 Building $(APP).app ($(CONFIGURATION))...\033[0m"
	@set -o pipefail; $(XCODEBUILD) -scheme $(APP) -configuration $(CONFIGURATION) build 2>&1 | tail -8

# `build` không bao giờ ghi ra ngoài DerivedData; chỉ `install` mới copy sản phẩm đi.
install: build ## Build the app and copy it into $(INSTALL_DIR)
	@APP_DIR=$$($(XCODEBUILD) -scheme $(APP) -configuration $(CONFIGURATION) -showBuildSettings 2>/dev/null | awk -F ' = ' '/ TARGET_BUILD_DIR / {print $$2}' | head -1); \
	if [ -d "$$APP_DIR/$(APP).app" ]; then \
		echo "📦 Installing $(APP).app to $(INSTALL_DIR)..."; \
		rm -rf "$(INSTALL_DIR)/$(APP).app" && cp -R "$$APP_DIR/$(APP).app" "$(INSTALL_DIR)/"; \
		echo "\033[1;32m✅ Installed $(INSTALL_DIR)/$(APP).app\033[0m"; \
	else \
		echo "\033[1;31m❌ $(APP).app not found in $$APP_DIR\033[0m"; \
		exit 1; \
	fi

run: install ## Build, install and launch the app
	@echo "\033[1;32m🚀 Launching $(APP)...\033[0m"
	@open "$(INSTALL_DIR)/$(APP).app"

clean: ## Clean build artifacts and caches
	@echo "\033[1;33m🧹 Cleaning build artifacts...\033[0m"
	@rm -rf $(PROJECT) build build_xcode dist .build .derivedData
	@echo "\033[1;32m✅ Clean complete!\033[0m"

# Tạo lại project khi project.yml hoặc spec dùng chung mới hơn project hiện có (hoặc chưa có project).
project: $(PROJECT)/project.pbxproj

$(PROJECT)/project.pbxproj: $(PROJECT_SPECS)
	@$(MAKE) generate
	@if [ -f "$@" ]; then touch "$@"; fi

generate: ## Regenerate the Xcode project using XcodeGen
	@if [ -n "$(XCODEGEN)" ]; then \
		echo "⚙️ Regenerating $(PROJECT) using XcodeGen..."; \
		$(XCODEGEN) generate; \
	else \
		echo "\033[1;33m⚠️ XcodeGen not installed (run 'brew install xcodegen' if desired).\033[0m"; \
	fi

setup: ## Install the Git pre-commit hook (.githooks)
	@if [ -d .githooks ]; then \
		git config core.hooksPath .githooks; \
		chmod +x .githooks/pre-commit; \
		echo "\033[1;32m✅ Pre-commit hook installed successfully!\033[0m"; \
	else \
		echo "\033[1;33m⚠️ $(APP) has no .githooks folder.\033[0m"; \
	fi

install-hooks: setup

pre-commit: ## Run pre-commit checks (format staged Swift files & lint)
	@echo "\033[1;35m⚡ Running pre-commit checks...\033[0m"
	@bash .githooks/pre-commit
