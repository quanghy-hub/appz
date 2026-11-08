# Monitor-Z Makefile: target chung (format, lint, build, run, generate, clean, hooks) ở ../shared/make/app.mk.

APP := Monitor-Z
LINT_FORMAT_CHECK := 1

include ../shared/make/app.mk

# Thêm/xóa file nguồn phải tạo lại .xcodeproj: thêm thư mục và file Swift vào điều kiện của project.pbxproj
# (app.mk chỉ so với project.yml nên project cũ sẽ không thấy file mới).
$(PROJECT)/project.pbxproj: $(shell find Sources Tests \( -name '*.swift' -o -type d \) -not -name '* *' 2>/dev/null)

.PHONY: test check coverage build-verify lint-strict

# Test không có TEST_HOST: nguồn app được biên dịch vào bundle test, nên không mở app thật (xem project.yml).
# pipefail: không để `| tail` nuốt exit code của xcodebuild (test fail vẫn phải làm make fail).
test: project ## Run unit test suite (unhosted, Swift Testing)
	@set -e; set -o pipefail; \
	echo "\033[1;34m🧪 Running Monitor-ZTests...\033[0m"; \
	$(XCODEBUILD) test -scheme $(APP) -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO 2>&1 | tail -40

# Kết quả coverage ghi vào đường dẫn riêng theo PID nên không cần xoá bundle cũ.
coverage: project ## Run tests with code coverage and print per-file report
	@set -e; set -o pipefail; \
	RESULT="$${TMPDIR:-/tmp}/monitorz-coverage-$$$$.xcresult"; \
	$(XCODEBUILD) test -scheme $(APP) -destination 'platform=macOS' -enableCodeCoverage YES -resultBundlePath "$$RESULT" CODE_SIGNING_ALLOWED=NO 2>&1 | tail -40; \
	echo "== targets"; \
	xcrun xccov view --report --only-targets "$$RESULT"; \
	echo "== per-file (lowest first)"; \
	xcrun xccov view --report "$$RESULT" | awk '/\.swift/ {print}' | sort -k2 -n | head -80

# Biên dịch Release để kiểm lỗi build nhưng KHÔNG cài vào /Applications (`make build` mới cài).
build-verify: project ## Compile the app (Release) without installing it
	@set -e; set -o pipefail; \
	echo "\033[1;34m🔨 Compiling $(APP) (Release, no install)...\033[0m"; \
	$(XCODEBUILD) -scheme $(APP) -configuration Release build CODE_SIGNING_ALLOWED=NO 2>&1 | tail -5

# `make lint` của app.mk không fail khi SwiftLint báo lỗi (lệnh trong recipe `if` không dừng); lint-strict dừng ở lỗi và cả cảnh báo (--strict).
lint-strict: format-check ## SwiftFormat check + SwiftLint, fails on lint errors
	@set -e; if [ -n "$(SWIFTLINT)" ]; then $(SWIFTLINT) lint --quiet --strict; else echo "SwiftLint not installed"; exit 1; fi

check: format lint-strict test build-verify ## Run format, strict lint, tests and a Release compile (does not install)
