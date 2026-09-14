#!/usr/bin/env bash
set -euo pipefail

# Color formatting
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

echo -e "${YELLOW}⚡ Setting up Monitor-Z development environment...${NC}"

# Check for Homebrew packages (swiftlint, swiftformat)
MISSING_TOOLS=()

if ! command -v swiftlint &> /dev/null; then
    MISSING_TOOLS+=("swiftlint")
fi

if ! command -v swiftformat &> /dev/null; then
    MISSING_TOOLS+=("swiftformat")
fi

if [ ${#MISSING_TOOLS[@]} -ne 0 ]; then
    echo -e "${RED}⚠️  Missing required tools: ${MISSING_TOOLS[*]}${NC}"
    echo -e "Please install them via Homebrew:"
    echo -e "  ${GREEN}brew install ${MISSING_TOOLS[*]}${NC}"
else
    echo -e "${GREEN}✓ All required linter/formatter tools installed.${NC}"
fi

# Set git hooks path
if [ -d ".git" ]; then
    git config core.hooksPath .githooks
    chmod +x .githooks/pre-commit 2>/dev/null || true
    echo -e "${GREEN}✓ Git core.hooksPath set to .githooks${NC}"
else
    echo -e "${YELLOW}⚠️  Not a git repository. Skipping git hooks configuration.${NC}"
fi

echo -e "${GREEN}🚀 Setup complete! Try running 'make lint' or 'make format'.${NC}"
