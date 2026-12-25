#!/usr/bin/env bash
#
# stage.sh
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# Installs TTS Studio into a staging folder with the layout the .deb, .rpm,
# and snap packages all use.
#
# Usage, from the repository root:
#   packaging/linux/stage.sh DESTDIR KIND      (KIND: deb, rpm, snap)

set -euo pipefail

DEST="${1:?usage: stage.sh DESTDIR deb|rpm|snap}"
KIND="${2:?usage: stage.sh DESTDIR deb|rpm|snap}"
case "$KIND" in deb|rpm|snap) ;; *) echo "Unknown package kind: $KIND" >&2; exit 2 ;; esac
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NAME=tts-studio
APPID=io.github.ILikeHostingServices.TtsStudio
SHARE="$DEST/usr/share/$NAME"

install -d "$SHARE/assets" "$SHARE/providers" "$DEST/usr/bin" "$DEST/usr/share/applications" \
           "$DEST/usr/share/metainfo" "$DEST/usr/share/icons/hicolor/256x256/apps" \
           "$DEST/usr/share/doc/$NAME"
install -m 644 "$ROOT"/*.py "$ROOT/ttsstudio_gui.pyw" "$SHARE/"
install -m 644 "$ROOT"/providers/*.py "$SHARE/providers/"
install -m 644 "$ROOT/assets/icon.png" "$SHARE/assets/icon.png"

# Launchers: the system Python (or the snap's), where the package dependencies
# put Tkinter, with -B so no cache files are written into the package folder
for pair in "tts-studio:ttsstudio.py" "tts-studio-gui:ttsstudio_gui.pyw"; do
    cmd="${pair%%:*}"; script="${pair#*:}"
    if [ "$KIND" = snap ]; then
        cat > "$DEST/usr/bin/$cmd" <<LAUNCHER
#!/bin/sh
for py in "\$SNAP/usr/bin/python3" /usr/bin/python3; do
    [ -x "\$py" ] && exec "\$py" -B "\$SNAP/usr/share/$NAME/$script" "\$@"
done
echo "Python 3 not found in the snap" >&2
exit 127
LAUNCHER
    else
        cat > "$DEST/usr/bin/$cmd" <<LAUNCHER
#!/bin/sh
exec /usr/bin/python3 -B "/usr/share/$NAME/$script" "\$@"
LAUNCHER
    fi
    chmod 755 "$DEST/usr/bin/$cmd"
done

install -m 644 "$ROOT/packaging/linux/$APPID.desktop" "$DEST/usr/share/applications/"
install -m 644 "$ROOT/packaging/linux/$APPID.metainfo.xml" "$DEST/usr/share/metainfo/"
install -m 644 "$ROOT/assets/icon.png" "$DEST/usr/share/icons/hicolor/256x256/apps/$APPID.png"
install -m 644 "$ROOT/LICENSE" "$DEST/usr/share/doc/$NAME/copyright"
install -m 644 "$ROOT/NOTICE" "$ROOT/README.md" "$DEST/usr/share/doc/$NAME/"
