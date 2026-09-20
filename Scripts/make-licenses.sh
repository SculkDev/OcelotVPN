#!/bin/bash
# Generates the third-party notices shipped inside the app.
#
# Ocelot links libopenconnect (LGPL 2.1) and carries the GnuTLS stack with it,
# several parts of which are LGPL v2.1 or v3. Those licences require the notices
# below and an offer of source, so this is a distribution requirement rather
# than a nicety. The list is generated from the dylibs actually bundled, so a
# new dependency cannot slip in unnoticed.
set -euo pipefail

APP="${1:?usage: make-licenses.sh <Ocelot.app> <source-url>}"
SOURCE_URL="${2:-https://gitlab.com/openconnect/openconnect}"
OUT="$APP/Contents/Resources/THIRD-PARTY-NOTICES.txt"

# library basename → "project|licence|homepage"
describe() {
	case "$1" in
		libopenconnect*) echo "OpenConnect|LGPL v2.1 or later|https://www.infradead.org/openconnect/" ;;
		libgnutls*)      echo "GnuTLS|LGPL v2.1 or later|https://www.gnutls.org/" ;;
		libnettle*|libhogweed*) echo "Nettle|LGPL v3 or later, or GPL v2 or later|https://www.lysator.liu.se/~nisse/nettle/" ;;
		libgmp*)         echo "GNU MP|LGPL v3 or later, or GPL v2 or later|https://gmplib.org/" ;;
		libtasn1*)       echo "GNU Libtasn1|LGPL v2.1 or later|https://www.gnu.org/software/libtasn1/" ;;
		libidn2*)        echo "GNU Libidn2|LGPL v3 or later, or GPL v2 or later|https://www.gnu.org/software/libidn/" ;;
		libunistring*)   echo "GNU libunistring|LGPL v3 or later|https://www.gnu.org/software/libunistring/" ;;
		libp11-kit*)     echo "p11-kit|BSD 3-Clause|https://p11-glue.github.io/p11-glue/p11-kit.html" ;;
		libxml2*)        echo "libxml2|MIT|https://gitlab.gnome.org/GNOME/libxml2" ;;
		libintl*)        echo "GNU gettext runtime|LGPL v2.1 or later|https://www.gnu.org/software/gettext/" ;;
		libz.*|libz.[0-9]*) echo "zlib|zlib licence|https://zlib.net/" ;;
		# Compression and text libraries that libxml2 may be built against.
		# Which of these appear depends on how Homebrew built libxml2 on the
		# machine doing the build, so they are all recorded here rather than
		# discovered one failed release at a time.
		liblz4*)         echo "LZ4|BSD 2-Clause (the library; the CLI is GPL v2)|https://lz4.org/" ;;
		libzstd*)        echo "Zstandard|BSD 3-Clause or GPL v2|https://facebook.github.io/zstd/" ;;
		libbrotli*)      echo "Brotli|MIT|https://github.com/google/brotli" ;;
		libiconv*)       echo "GNU libiconv|LGPL v2.1 or later|https://www.gnu.org/software/libiconv/" ;;
		libicu*)         echo "ICU|Unicode licence|https://icu.unicode.org/" ;;
		*)               echo "UNKNOWN|UNKNOWN|-" ;;
	esac
}

{
	cat <<'HEADER'
Third-party software in Ocelot
==============================

Ocelot is a front end for OpenConnect. It links OpenConnect as a shared library
and ships that library, together with its dependencies, inside this bundle in
Contents/Frameworks.

Each of the components below is dynamically linked, and its unmodified shared
library is included in the bundle, so it can be replaced with a compatible
version of your own — which is what the LGPL asks for. Note that doing so
invalidates the application's code signature; macOS will then require the app to
be re-signed or run with Gatekeeper's permission.

Complete corresponding source code for every LGPL and GPL component listed here
is available, and will be provided on request for at least three years.

HEADER
	printf 'Source for OpenConnect and Ocelot: %s\n\n' "$SOURCE_URL"
	printf 'Components shipped in this build\n'
	printf -- '--------------------------------\n\n'

	unknown=0
	for lib in "$APP"/Contents/Frameworks/*.dylib; do
		[ -f "$lib" ] || continue
		name=$(basename "$lib")
		IFS='|' read -r project licence home <<<"$(describe "$name")"
		if [ "$project" = "UNKNOWN" ]; then
			printf 'error: no licence recorded for %s\n' "$name" >&2
			printf '       Shipping a library without its licence is a compliance\n' >&2
			printf '       failure, so this build stops. Add a case for it to\n' >&2
			printf '       describe() in Scripts/make-licenses.sh.\n' >&2
			unknown=1
			continue
		fi
		printf '%s\n  library:  %s\n  licence:  %s\n  homepage: %s\n\n' \
			"$project" "$name" "$licence" "$home"
	done

	cat <<'FOOTER'
vpnc-script
  licence:  GPL v2 or later
  homepage: https://gitlab.com/openconnect/vpnc-scripts
  Shipped verbatim in Contents/Resources/vpnc-script; the file is its own source.

Ocelot itself
  licence:  LGPL v2.1 or later, matching OpenConnect.
  source:   see the URL above; the full licence text is in LICENSE.
FOOTER

	# A new dependency must not ship without a licence entry.
	[ "$unknown" = 0 ] || exit 1
} > "$OUT"

printf 'wrote %s (%s components)\n' \
	"${OUT#"$APP"/}" "$(ls "$APP"/Contents/Frameworks/*.dylib 2>/dev/null | wc -l | tr -d ' ')"
