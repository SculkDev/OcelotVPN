#!/bin/bash
# Prepares the GitHub Actions secrets for signing and notarising a release.
#
# Secret values are copied to the clipboard and never printed, written to the
# shell history, or left on disk. Run one subcommand at a time, paste into
# GitHub, then move on.
#
#   ./Scripts/prepare-secrets.sh identity
#   ./Scripts/prepare-secrets.sh notary-key ~/Downloads/AuthKey_ABC123XYZ.p8
#   ./Scripts/prepare-secrets.sh check
set -euo pipefail

WORK=""
cleanup() {
	# Overwrite before unlinking: a private key should not linger in free space.
	if [ -n "$WORK" ] && [ -d "$WORK" ]; then
		find "$WORK" -type f -exec rm -P {} + 2>/dev/null || true
		rm -rf "$WORK"
	fi
}
trap cleanup EXIT INT TERM

note()  { printf '\033[1m%s\033[0m\n' "$*"; }
warn()  { printf '\033[33m%s\033[0m\n' "$*" >&2; }
fail()  { printf '\033[31merror: %s\033[0m\n' "$*" >&2; exit 1; }

identity_name() {
	security find-identity -v -p codesigning 2>/dev/null |
		sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1
}

cmd_identity() {
	local name count
	name=$(identity_name)
	[ -n "$name" ] || fail "no Developer ID Application identity in the keychain"

	count=$(security find-identity -v -p codesigning | grep -c 'Developer ID Application' || true)
	if [ "$count" -gt 1 ]; then
		warn "note: $count Developer ID identities found; all of them will be"
		warn "      exported together. codesign picks the right one by name."
	fi

	note "Exporting: $name"
	printf 'Choose a password for the .p12 export.\n'
	printf 'You will store it as the DEVELOPER_ID_P12_PASSWORD secret.\n\n'

	local pass confirm
	read -r -s -p "  password: " pass; printf '\n'
	read -r -s -p "  again:    " confirm; printf '\n\n'
	[ -n "$pass" ] || fail "an empty password will not import on the runner"
	[ "$pass" = "$confirm" ] || fail "passwords do not match"

	WORK=$(mktemp -d); chmod 700 "$WORK"
	# macOS will ask permission to export the private key; that prompt is
	# expected and is the keychain doing its job.
	security export -t identities -f pkcs12 -P "$pass" -o "$WORK/identity.p12" \
		>/dev/null 2>&1 || fail "export failed (did you allow the keychain prompt?)"

	base64 -i "$WORK/identity.p12" | tr -d '\n' | pbcopy
	note "Copied to the clipboard: DEVELOPER_ID_P12_BASE64"
	printf '  Paste it into the repository'\''s "release" environment now.\n'
	printf '  Then add DEVELOPER_ID_P12_PASSWORD with the password you just chose.\n'
}

cmd_notary_key() {
	local key="${1:-}"
	[ -n "$key" ] || fail "usage: prepare-secrets.sh notary-key <AuthKey_XXXX.p8>"
	[ -f "$key" ] || fail "no such file: $key"
	case "$key" in *.p8) ;; *) fail "expected a .p8 key from App Store Connect" ;; esac

	base64 -i "$key" | tr -d '\n' | pbcopy
	note "Copied to the clipboard: NOTARY_KEY_P8_BASE64"

	# The key ID is part of the filename Apple gives you.
	local key_id
	key_id=$(basename "$key" .p8 | sed 's/^AuthKey_//')
	printf '  NOTARY_KEY_ID looks like: %s\n' "$key_id"
	printf '  NOTARY_ISSUER_ID is the UUID shown above the key list in\n'
	printf '  App Store Connect > Users and Access > Integrations > Keys.\n\n'
	warn "Apple lets you download this key once. Keep your copy somewhere safe,"
	warn "or you will have to revoke it and issue a new one."
}

cmd_check() {
	local name
	name=$(identity_name)
	if [ -n "$name" ]; then
		note "signing identity: $name"
	else
		warn "signing identity: none found"
	fi

	printf 'team id:          %s\n' \
		"$(printf '%s' "$name" | sed -n 's/.*(\([A-Z0-9]*\))$/\1/p')"

	if xcrun --find notarytool >/dev/null 2>&1; then
		note "notarytool:       present"
	else
		warn "notarytool:       missing (install Xcode command line tools)"
	fi

	printf '\nSecrets to set on the repository'\''s "release" environment:\n'
	printf '  DEVELOPER_ID_P12_BASE64      ./Scripts/prepare-secrets.sh identity\n'
	printf '  DEVELOPER_ID_P12_PASSWORD    chosen during that export\n'
	printf '  NOTARY_KEY_P8_BASE64         ./Scripts/prepare-secrets.sh notary-key <file>\n'
	printf '  NOTARY_KEY_ID                from the key filename\n'
	printf '  NOTARY_ISSUER_ID             from App Store Connect\n'
}

case "${1:-}" in
	identity)   cmd_identity ;;
	notary-key) shift; cmd_notary_key "${1:-}" ;;
	check)      cmd_check ;;
	*)
		printf 'usage: %s {identity|notary-key <AuthKey_XXXX.p8>|check}\n' "$(basename "$0")"
		exit 1
		;;
esac
