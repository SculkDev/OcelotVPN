#!/bin/bash
# Prints the highest minimum macOS version among the Mach-O files in a bundle.
#
# Ocelot's own code targets an older macOS than the Homebrew dylibs it carries,
# and the bundle can only run where *every* piece can. Reading it back from the
# binaries keeps Info.plist honest instead of optimistic.
set -euo pipefail

APP="${1:?usage: effective-min-macos.sh <Ocelot.app>}"
FALLBACK="${2:-14.0}"

highest=""
for file in "$APP"/Contents/MacOS/* "$APP"/Contents/Frameworks/*.dylib; do
	[ -f "$file" ] || continue
	minos=$(otool -l "$file" 2>/dev/null |
		awk '/LC_BUILD_VERSION/ {found=1} found && /^ *minos/ {print $2; found=0}' |
		head -1)
	[ -n "$minos" ] || continue
	if [ -z "$highest" ]; then
		highest="$minos"
	else
		highest=$(printf '%s\n%s\n' "$highest" "$minos" | sort -V | tail -1)
	fi
done

printf '%s\n' "${highest:-$FALLBACK}"
