# TranslatZ Makefile: target chung (format, lint, build, run, generate, clean, hooks) ở ../shared/make/app.mk.

APP := TranslatZ
LINT_FORMAT_CHECK := 1

include ../shared/make/app.mk

# Thêm/xóa file nguồn phải tạo lại .xcodeproj: thêm thư mục và file Swift vào điều kiện của project.pbxproj
# (app.mk chỉ so với project.yml nên project cũ sẽ không thấy file mới).
$(PROJECT)/project.pbxproj: $(shell find Sources Tests \( -name '*.swift' -o -type d \) 2>/dev/null)

.PHONY: test check coverage build-verify lint-strict

# pipefail: không để `| tail` nuốt exit code của xcodebuild (test fail vẫn phải làm make fail).
test: project ## Run unit test suite (TranslatZTests via xcodebuild)
	@set -e; set -o pipefail; \
	echo "\033[1;34m🧪 Running TranslatZTests...\033[0m"; \
	$(XCODEBUILD) test -scheme TranslatZTests -destination 'platform=macOS' 2>&1 | tail -40

# Kết quả coverage ghi vào coverage/ trong app rồi xoá khi xong (trước đây rác .xcresult nằm lại $TMPDIR).
coverage: project ## Run tests with code coverage and print per-file report
	@set -e; set -o pipefail; \
	RESULT="$(CURDIR)/coverage/TranslatZTests.xcresult"; \
	rm -rf "$(CURDIR)/coverage"; \
	mkdir -p "$(CURDIR)/coverage"; \
	trap 'rm -rf "$(CURDIR)/coverage"' EXIT; \
	$(XCODEBUILD) test -scheme TranslatZTests -destination 'platform=macOS' -enableCodeCoverage YES -resultBundlePath "$$RESULT" 2>&1 | tail -40; \
	echo "== targets"; \
	xcrun xccov view --report --only-targets "$$RESULT"; \
	echo "== per-file (lowest first)"; \
	xcrun xccov view --report "$$RESULT" | awk '/\.swift/ {print}' | sort -k2 -n | head -80

# Biên dịch Release để kiểm lỗi build nhưng KHÔNG cài vào /Applications (`make build` mới cài).
build-verify: project ## Compile the app (Release) without installing it
	@set -e; set -o pipefail; \
	echo "\033[1;34m🔨 Compiling $(APP) (Release, no install)...\033[0m"; \
	$(XCODEBUILD) -scheme $(APP) -configuration Release build 2>&1 | tail -5

# `make lint` của app.mk không fail khi SwiftLint báo lỗi (lệnh trong recipe `if` không dừng); lint-strict dừng ở lỗi.
lint-strict: format-check ## SwiftFormat check + SwiftLint, fails on lint errors
	@set -e; if [ -n "$(SWIFTLINT)" ]; then $(SWIFTLINT) lint --quiet; else echo "SwiftLint not installed"; exit 1; fi

check: format lint-strict test build-verify ## Run format, strict lint, tests and a Release compile (does not install)
