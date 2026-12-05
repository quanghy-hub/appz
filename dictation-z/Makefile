# Dictation-Z Makefile: target chung ở ../shared/make/app.mk.

APP := DictationZ
LINT_FORMAT_CHECK := 1

include ../shared/make/app.mk

# Thêm/xoá file nguồn phải tạo lại project.
$(PROJECT)/project.pbxproj: $(shell find Sources Tests \( -name '*.swift' -o -type d \) -not -name '* *' 2>/dev/null)

.PHONY: test check build-verify

test: project ## Run unit tests (unhosted, Swift Testing)
	@set -e; set -o pipefail; \
	echo "\033[1;34m🧪 Running DictationZTests...\033[0m"; \
	$(XCODEBUILD) test -scheme $(APP) -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO 2>&1 | tail -30

build-verify: project ## Compile Release without installing
	@set -e; set -o pipefail; \
	echo "\033[1;34m🔨 Compiling $(APP) (Release, no install)...\033[0m"; \
	$(XCODEBUILD) -scheme $(APP) -configuration Release build CODE_SIGNING_ALLOWED=NO 2>&1 | tail -20

check: format lint-strict test build-verify ## format + lint + test + Release compile
