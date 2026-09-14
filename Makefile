# Appz Monorepo Root Makefile

.PHONY: help build-all test-all clean-all generate-all format-all lint-all

help: ## Show help
	@echo "⚡ Appz Monorepo Commands:"
	@echo "  make build-all     Build all macOS apps"
	@echo "  make test-all      Run test suites for all apps and shared libraries"
	@echo "  make generate-all  Generate Xcode projects using XcodeGen"
	@echo "  make clean-all     Clean generated Xcode projects and build caches"

generate-all: ## Generate all .xcodeproj from project.yml
	@$(MAKE) -C monitor generate
	@$(MAKE) -C tapmouse generate
	@$(MAKE) -C translat-z generate

build-all: generate-all ## Build all apps
	@$(MAKE) -C monitor build
	@$(MAKE) -C tapmouse build
	@$(MAKE) -C translat-z build

test-all: ## Run all tests
	@echo "🧪 Testing AppzKit..."
	@swift test --package-path shared/AppzKit
	@echo "🧪 Testing Monitor-Z..."
	@$(MAKE) -C monitor test
	@echo "🧪 Testing TapMouse..."
	@$(MAKE) -C tapmouse test-fast
	@echo "🧪 Testing Translat-Z..."
	@$(MAKE) -C translat-z test

clean-all: ## Clean all build artifacts and generated projects
	@$(MAKE) -C monitor clean
	@$(MAKE) -C tapmouse clean
	@$(MAKE) -C translat-z clean
	@rm -rf .build
