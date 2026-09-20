#!/bin/sh
# Downloads the canonical vpnc-script, which openconnect runs to configure
# routes and DNS. It is maintained separately from openconnect itself and is not
# checked into this repository.
set -eu

DEST="${1:?usage: fetch-vpnc-script.sh <destination>}"
URL="https://gitlab.com/openconnect/vpnc-scripts/-/raw/master/vpnc-script"

mkdir -p "$(dirname "$DEST")"
printf 'Fetching vpnc-script…\n'
curl -fsSL "$URL" -o "$DEST.tmp"

# A truncated download would silently break every connection attempt.
if ! head -1 "$DEST.tmp" | grep -q '^#!'; then
	printf 'error: downloaded file is not a script\n' >&2
	rm -f "$DEST.tmp"
	exit 1
fi

mv "$DEST.tmp" "$DEST"
chmod 755 "$DEST"
printf 'vpnc-script -> %s\n' "$DEST"
