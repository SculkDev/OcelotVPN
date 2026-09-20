#!/bin/bash
# Checks, in seconds, the things Apple's notary service would otherwise tell you
# about after a ten-minute round trip — and often only as "Invalid" with the
# detail buried in a log you have to fetch separately.
set -uo pipefail

APP="${1:?usage: preflight.sh <Ocelot.app>}"
FAILURES=0

pass() { printf '  \033[32m✓\033[0m %s\n' "$*"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$*"; FAILURES=$((FAILURES + 1)); }
info() { printf '    %s\n' "$*"; }

printf '\033[1mPre-flight for %s\033[0m\n\n' "$APP"

[ -d "$APP" ] || { fail "no such bundle"; exit 1; }

# --- signature ---------------------------------------------------------------
if codesign --verify --deep --strict --verbose=1 "$APP" 2>/dev/null; then
	pass "signature verifies (deep, strict)"
else
	fail "signature does not verify"
	codesign --verify --deep --strict "$APP" 2>&1 | sed 's/^/    /' | head -5
fi

details=$(codesign -dvv "$APP" 2>&1)

# Notarisation requires a Developer ID identity; ad-hoc is rejected outright.
if printf '%s' "$details" | grep -q 'Authority=Developer ID Application'; then
	pass "signed with a Developer ID"
	info "$(printf '%s' "$details" | sed -n 's/^Authority=\(Developer ID Application.*\)/\1/p')"
else
	fail "not signed with a Developer ID (ad-hoc builds cannot be notarised)"
fi

# The hardened runtime is mandatory.
if printf '%s' "$details" | grep -q 'flags=.*runtime'; then
	pass "hardened runtime enabled"
else
	fail "hardened runtime missing — sign with --options runtime"
fi

# A secure timestamp, not a local clock reading.
if printf '%s' "$details" | grep -q '^Timestamp='; then
	pass "secure timestamp present"
elif printf '%s' "$details" | grep -q 'Signed Time='; then
	fail "signed with --timestamp=none; the notary service requires a secure timestamp"
else
	fail "no timestamp at all"
fi

# --- entitlements ------------------------------------------------------------
entitlements=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null || true)
if printf '%s' "$entitlements" | grep -q 'get-task-allow'; then
	fail "com.apple.security.get-task-allow is set — that is a debug build"
else
	pass "no debug entitlement"
fi
if printf '%s' "$entitlements" | grep -q 'disable-library-validation'; then
	fail "library validation is disabled; that is only for ad-hoc builds"
else
	pass "library validation left enabled"
fi

# --- nested code -------------------------------------------------------------
unsigned=0
while IFS= read -r binary; do
	codesign --verify --strict "$binary" >/dev/null 2>&1 || {
		fail "nested code not properly signed: ${binary#"$APP"/}"
		unsigned=$((unsigned + 1))
	}
done < <(find "$APP/Contents/MacOS" "$APP/Contents/Frameworks" -type f 2>/dev/null)
[ "$unsigned" = 0 ] && pass "every nested binary is signed"

# Everything must carry the same team, or library validation fails at runtime.
teams=$(for binary in "$APP"/Contents/MacOS/* "$APP"/Contents/Frameworks/*.dylib; do
		[ -f "$binary" ] || continue
		codesign -dvv "$binary" 2>&1 | sed -n 's/^TeamIdentifier=//p'
	done | sort -u)
if [ "$(printf '%s\n' "$teams" | grep -c .)" -le 1 ]; then
	pass "one team identifier throughout ($(printf '%s' "$teams"))"
else
	fail "mixed team identifiers: $(printf '%s' "$teams" | tr '\n' ' ')"
fi

# --- runtime sanity ----------------------------------------------------------
# A dylib that cannot be found will not stop notarisation, but it does stop the
# app, and this is the cheapest place to notice.
if otool -L "$APP/Contents/MacOS/OcelotHelper" 2>/dev/null |
		awk 'NR>1 {print $1}' | grep -qE '^/opt/homebrew|^/usr/local'; then
	fail "the helper still links Homebrew paths; run Scripts/bundle-dylibs.sh"
else
	pass "no Homebrew paths left in the helper"
fi

# --- what a user's Mac will say ---------------------------------------------
assessment=$(spctl -a -t exec -vv "$APP" 2>&1)
if printf '%s' "$assessment" | grep -q 'accepted'; then
	pass "Gatekeeper accepts it (already notarised and stapled)"
elif printf '%s' "$assessment" | grep -q 'Unnotarized Developer ID'; then
	info "Gatekeeper: not notarised yet — that is what you are about to fix"
else
	fail "Gatekeeper: $(printf '%s' "$assessment" | tail -1)"
fi

printf '\n'
if [ "$FAILURES" = 0 ]; then
	printf '\033[1;32mReady to submit.\033[0m\n'
else
	printf '\033[1;31m%d problem(s) — fix these before submitting.\033[0m\n' "$FAILURES"
	exit 1
fi
