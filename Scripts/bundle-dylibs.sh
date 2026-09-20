#!/bin/bash
# Copies the Homebrew dylibs that Ocelot's binaries link against into the app
# bundle and rewrites their load commands, so the app runs on a Mac without
# Homebrew installed. libopenconnect itself is built from this source tree and
# is carried the same way.
#
# Written for the bash 3.2 that ships with macOS: no associative arrays.
set -euo pipefail

APP="${1:?usage: bundle-dylibs.sh <Ocelot.app>}"
FRAMEWORKS="$APP/Contents/Frameworks"
mkdir -p "$FRAMEWORKS"

# Anything outside /usr/lib and /System is ours to carry.
is_external() {
	case "$1" in
		/usr/lib/*|/System/*|@*) return 1 ;;
		*) return 0 ;;
	esac
}

# Every Mach-O we ship gets scanned; each can pull in more dylibs.
queue=""
for binary in "$APP/Contents/MacOS/Ocelot" "$APP/Contents/MacOS/OcelotHelper"; do
	[ -f "$binary" ] && queue="$queue $binary"
done

seen=" "
count=0

while [ -n "${queue// /}" ]; do
	set -- $queue
	current="$1"
	shift
	queue="$*"

	for dep in $(otool -L "$current" | tail -n +2 | awk '{print $1}'); do
		is_external "$dep" || continue
		name=$(basename "$dep")

		case "$seen" in
			*" $name "*) ;;
			*)
				seen="$seen$name "
				if [ ! -f "$dep" ]; then
					printf 'warning: %s not found, skipping\n' "$dep" >&2
					continue
				fi
				cp -f "$dep" "$FRAMEWORKS/$name"
				chmod u+w "$FRAMEWORKS/$name"
				install_name_tool -id "@rpath/$name" "$FRAMEWORKS/$name" 2>/dev/null || true
				queue="$queue $FRAMEWORKS/$name"
				count=$((count + 1))
				;;
		esac

		install_name_tool -change "$dep" "@rpath/$name" "$current" 2>/dev/null || true
	done
done

# The executables sit in Contents/MacOS, the dylibs in Contents/Frameworks.
for binary in "$APP/Contents/MacOS/Ocelot" "$APP/Contents/MacOS/OcelotHelper"; do
	[ -f "$binary" ] || continue
	install_name_tool -add_rpath "@executable_path/../Frameworks" "$binary" 2>/dev/null || true
done
for lib in "$FRAMEWORKS"/*.dylib; do
	[ -f "$lib" ] || continue
	install_name_tool -add_rpath "@loader_path" "$lib" 2>/dev/null || true
done

printf 'bundled %d dylibs\n' "$count"
