#!/usr/bin/env bash
#
# test_formula.sh
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Installs a formula file in a throwaway local tap, tests the command, the app
# bundle, and the window, then uninstalls.
#
# Usage (macOS with Homebrew):  test_formula.sh path/to/tts-studio.rb VERSION

set -euo pipefail

FORMULA="${1:?usage: test_formula.sh FORMULA.rb VERSION}"
VERSION="${2:?usage: test_formula.sh FORMULA.rb VERSION}"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1

brew tap-new --no-git ilhs/ci >/dev/null 2>&1 || true
TAP="$(brew --repository)/Library/Taps/ilhs/homebrew-ci"
mkdir -p "$TAP/Formula"
cp "$FORMULA" "$TAP/Formula/tts-studio.rb"
brew trust ilhs/ci >/dev/null 2>&1 || true

brew install --formula ilhs/ci/tts-studio
brew test ilhs/ci/tts-studio
tts-studio --version | grep -q "v$VERSION"

app="$(brew --prefix ilhs/ci/tts-studio)/TTS Studio.app"
test -x "$app/Contents/MacOS/TTS Studio"
plutil -lint "$app/Contents/Info.plist"

# macOS has no timeout command; perl's alarm stops a hung window after 120 s
title="$(perl -e 'alarm shift; exec @ARGV' 120 tts-studio-gui --smoke-test)"
echo "Window title: $title"
[ "$title" = "TTS Studio v$VERSION" ]

brew uninstall --formula ilhs/ci/tts-studio
brew untap ilhs/ci >/dev/null
echo "Homebrew formula v$VERSION works."
