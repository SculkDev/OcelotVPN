#!/bin/bash
# Builds the styled disk image: generated background artwork, a window that
# opens at a fixed size with the icons already positioned, and an Applications
# symlink to drag onto.
#
# The layout lives in the volume's .DS_Store, which is written here by dmgbuild
# rather than by Finder. Finder is the traditional route, but on recent macOS it
# frequently writes nothing when driven by AppleScript, and it is unreachable
# from a CI runner with no login session — so the traditional route cannot
# produce a release. dmgbuild needs neither.
set -euo pipefail

APP="${1:?usage: make-dmg.sh <Ocelot.app> <output.dmg> <volume-name> [venv]}"
DMG="${2:?missing output path}"
VOLUME="${3:-Ocelot}"
VENV="${4:-.build/dmgvenv}"

HERE=$(cd "$(dirname "$0")" && pwd)
SETTINGS="$HERE/../Resources/dmg/settings.py"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT INT TERM

# dmgbuild is a Python package, kept in a virtual environment so it never
# touches the system interpreter.
if [ ! -x "$VENV/bin/dmgbuild" ]; then
	printf 'installing dmgbuild\n'
	python3 -m venv "$VENV" >/dev/null
	"$VENV/bin/pip" -q install dmgbuild >/dev/null 2>&1 ||
		"$VENV/bin/pip" install dmgbuild
fi

printf 'drawing the background\n'
swift "$HERE/make-dmg-background.swift" "$STAGE" >/dev/null
# Finder picks the right resolution out of a multi-page TIFF; a bare PNG is
# drawn at 1x and looks soft on every Mac sold in the last decade.
tiffutil -cathidpicheck "$STAGE/background.png" "$STAGE/background@2x.png" \
	-out "$STAGE/background.tiff" >/dev/null 2>&1

ICON="$APP/Contents/Resources/Ocelot.icns"
ICON_ARG=()
[ -f "$ICON" ] && ICON_ARG=(-D "icon=$ICON")

printf 'building the image\n'
rm -f "$DMG"
"$VENV/bin/dmgbuild" \
	-s "$SETTINGS" \
	-D "app=$APP" \
	-D "background=$STAGE/background.tiff" \
	"${ICON_ARG[@]}" \
	"$VOLUME" "$DMG"

printf '%s\n' "$DMG"
