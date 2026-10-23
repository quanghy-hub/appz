# Appz Monorepo Root Makefile

.PHONY: help build-all test-all clean-all generate-all format-all lint-all

help: ## Show help
	@echo "⚡ Appz Monorepo Commands:"
	@echo "  make build-all     Build all macOS apps"
	@echo "  make test-all      Run test suites for all apps and shared libraries"
	@echo "  make generate-all  Generate Xcode projects using XcodeGen"
	@echo "  make format-all    Format AppzKit and all apps with SwiftFormat"
	@echo "  make lint-all      Check formatting and SwiftLint for AppzKit and all apps"
	@echo "  make clean-all     Clean generated Xcode projects and build caches"

APPS := monitor tapmouse translat-z seek

format-all: ## Format AppzKit and all apps
	@cd shared/AppzKit && swiftformat .
	@for app in $(APPS); do $(MAKE) -C $$app format || exit 1; done

lint-all: ## Check formatting and SwiftLint for AppzKit and all apps (fails on any finding)
	@echo "🔍 Linting AppzKit..."
	@cd shared/AppzKit && swiftformat --lint . && swiftlint lint --quiet --strict
	@for app in $(APPS); do echo "🔍 Linting $$app..."; (cd $$app && swiftformat --lint . && swiftlint lint --quiet --strict) || exit 1; done
	@echo "✅ No lint or format findings."

generate-all: ## Generate all .xcodeproj from project.yml
	@$(MAKE) -C monitor generate
	@$(MAKE) -C tapmouse generate
	@$(MAKE) -C translat-z generate
	@$(MAKE) -C seek generate

build-all: generate-all ## Build all apps
	@$(MAKE) -C monitor build
	@$(MAKE) -C tapmouse build
	@$(MAKE) -C translat-z build
	@$(MAKE) -C seek build

test-all: ## Run all tests
	@echo "🧪 Testing AppzKit..."
	@swift test --package-path shared/AppzKit
	@echo "🧪 Testing Monitor-Z..."
	@$(MAKE) -C monitor test
	@echo "🧪 Testing TapMouse..."
	@$(MAKE) -C tapmouse test-fast
	@echo "🧪 Testing Translat-Z..."
	@$(MAKE) -C translat-z test
	@echo "🧪 Testing Seek..."
	@$(MAKE) -C seek test

clean-all: ## Clean all build artifacts and generated projects
	@$(MAKE) -C monitor clean
	@$(MAKE) -C tapmouse clean
	@$(MAKE) -C translat-z clean
	@$(MAKE) -C seek clean
	@rm -rf .build
