#!/usr/bin/env bash
#
# test_package.sh
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Installs a built package in a clean container, checks the command and the
# window, and uninstalls it.
#
# Usage (as root):  test_package.sh deb|fedora VERSION PACKAGE_FOLDER

set -euo pipefail

FAMILY="${1:?usage: test_package.sh deb|fedora VERSION FOLDER}"
VERSION="${2:?}"
FOLDER="$(cd "${3:?}" && pwd)"

case "$FAMILY" in
    deb)
        export DEBIAN_FRONTEND=noninteractive
        apt-get update -qq
        apt-get install -y -qq "$FOLDER"/*.deb xvfb xauth >/dev/null ;;
    fedora)
        dnf install -y -q "$FOLDER"/*.rpm xorg-x11-server-Xvfb xorg-x11-xauth >/dev/null ;;
    *) echo "Unknown family: $FAMILY" >&2; exit 2 ;;
esac

tts-studio --version | grep -q "v$VERSION"
title="$(timeout 120 xvfb-run -a tts-studio-gui --smoke-test)"
echo "Window title: $title"
[ "$title" = "TTS Studio v$VERSION" ]

# A real conversion with the distribution's ffmpeg and Python
PYTHONPATH=/usr/share/tts-studio python3 -B - <<'PY'
import audio
audio.convert(["-f", "lavfi", "-i", "sine=duration=1"], "/tmp/t.wav", 8000, 1.25, True)
PY
test -s /tmp/t.wav

case "$FAMILY" in
    deb) apt-get remove -y -qq tts-studio >/dev/null ;;
    fedora) dnf remove -y -q tts-studio >/dev/null ;;
esac
test ! -e /usr/bin/tts-studio
echo "Package v$VERSION works."
