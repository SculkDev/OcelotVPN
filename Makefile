# Ocelot — a macOS front end for OpenConnect.
#
#   make app              build and assemble Ocelot.app (signs if a Developer ID is present)
#   make test             run the unit tests
#   make run              build, then launch it
#   make openconnect      build openconnect from the surrounding source tree
#   make vpnc-script      download the routing script openconnect needs
#   make install          copy Ocelot.app to /Applications
#   make install-helper-dev   register the root helper without a Developer ID
#   make preflight        check locally what the notary service would reject
#   make notary-setup     store notarisation credentials in the keychain (once)
#   make dmg              build a distributable disk image
#   make notarize         submit the disk image to Apple and staple the ticket
#   make release          app -> dmg -> notarize -> verify, in one go
#   make clean

SHELL := /bin/bash

APP_NAME    := Ocelot
BUNDLE_ID   := org.openconnect.Ocelot
HELPER_ID   := $(BUNDLE_ID).Helper
VERSION     := 1.0.0
# Where the corresponding source can be obtained, as the LGPL requires.
SOURCE_URL  ?= https://github.com/mraliscoder/OcelotVPN
# Published manifest the app polls for new versions. Override per deployment:
#   make dist UPDATE_FEED_URL=https://ocelot.example.com/updates.json
# GitHub redirects this to the newest non-prerelease release's asset, so the
# manifest publishes itself with each release — nothing to commit afterwards.
UPDATE_FEED_URL ?= https://github.com/mraliscoder/OcelotVPN/releases/latest/download/updates.json
BUILD       := $(shell git rev-parse --short HEAD 2>/dev/null || echo dev)

# Where the openconnect source lives. In this checkout it is the parent
# directory; in the standalone OcelotVPN repository it is a git submodule, so a
# build always pins a known openconnect revision.
OPENCONNECT_SRC ?= $(if $(wildcard ../configure.ac),..,vendor/openconnect)
OC_SRC      := $(abspath $(OPENCONNECT_SRC))
# openconnect's version.sh checks `[ -d .git ]`, but a submodule's .git is a
# *file* pointing elsewhere — so without this the build stamps itself
# "v9.21-unknown" and the About pane reports a version that does not exist.
OC_GIT_DIR  := $(shell git -C $(OC_SRC) rev-parse --absolute-git-dir 2>/dev/null)
OC_GIT_ENV  := $(if $(OC_GIT_DIR),GIT_DIR="$(OC_GIT_DIR)" GIT_WORK_TREE="$(OC_SRC)",)

BUILD_DIR   := .build
APP         := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS    := $(APP)/Contents
OC_BUILD    := $(BUILD_DIR)/oc-build
OC_ROOT     := $(BUILD_DIR)/oc-root
OC_BIN      := $(OC_ROOT)/sbin/openconnect
VPNC_SCRIPT := $(BUILD_DIR)/vpnc-script
ICONSET     := $(BUILD_DIR)/$(APP_NAME).iconset
ICNS        := $(BUILD_DIR)/$(APP_NAME).icns

SWIFT_CONF  ?= release

# Keep the C build in step with the Swift deployment target, otherwise the
# bundled dylibs are stamped for the host's SDK and the app cannot run on the
# macOS version its Info.plist claims to support.
MIN_MACOS   := 14.0
export MACOSX_DEPLOYMENT_TARGET := $(MIN_MACOS)
SWIFT_BIN   := $(shell swift build -c $(SWIFT_CONF) --show-bin-path 2>/dev/null)

# Homebrew prefixes for the openconnect build.
BREW        := $(shell command -v brew 2>/dev/null && brew --prefix || echo /opt/homebrew)
BREW_PREFIX := $(shell brew --prefix 2>/dev/null || echo /opt/homebrew)
PKG_PATH    := $(BREW_PREFIX)/opt/libxml2/lib/pkgconfig:$(BREW_PREFIX)/lib/pkgconfig:$(BREW_PREFIX)/opt/gnutls/lib/pkgconfig
GETTEXT_BIN := $(BREW_PREFIX)/opt/gettext/bin

# Signing. A Developer ID Application identity is used when one is installed;
# otherwise we fall back to ad-hoc signing, which is enough for local use but
# not for SMAppService registration.
IDENTITY_LINE := $(shell security find-identity -v -p codesigning 2>/dev/null | grep 'Developer ID Application' | head -1)
IDENTITY_NAME := $(shell printf '%s' '$(IDENTITY_LINE)' | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p')
TEAM_ID       := $(shell printf '%s' '$(IDENTITY_NAME)' | sed -n 's/.*(\([A-Z0-9][A-Z0-9]*\))$$/\1/p')

# Notarisation requires a secure timestamp from Apple's server; ad-hoc builds
# cannot have one and do not need it.
TIMESTAMP := --timestamp

ifeq ($(strip $(TEAM_ID)),)
  SIGN_ID            := -
  TIMESTAMP          := --timestamp=none
  CLIENT_REQUIREMENT := identifier "$(BUNDLE_ID)"
  SIGN_KIND          := ad-hoc
  # Ad-hoc builds must opt out of library validation; see the entitlements file.
  APP_ENTITLEMENTS    := Resources/Adhoc.entitlements
  HELPER_ENTITLEMENTS := Resources/Adhoc.entitlements
else
  SIGN_ID            := $(IDENTITY_NAME)
  CLIENT_REQUIREMENT := identifier "$(BUNDLE_ID)" and anchor apple generic and certificate leaf[subject.OU] = "$(TEAM_ID)"
  SIGN_KIND          := Developer ID ($(TEAM_ID))
  APP_ENTITLEMENTS    := Resources/App/Ocelot.entitlements
  HELPER_ENTITLEMENTS := Resources/Helper/Helper.entitlements
endif

.PHONY: all app swift test openconnect vpnc-script icon sign run install \
        install-helper-dev uninstall-helper-dev clean distclean identity \
        dmg notarize release verify-release dist preflight notary-setup

all: app

identity:
	@printf 'Signing mode: %s\n' '$(SIGN_KIND)'
	@printf 'Client requirement: %s\n' '$(CLIENT_REQUIREMENT)'

# ---------------------------------------------------------------- openconnect

$(OC_BUILD)/Makefile:
	@printf '\033[1m==> configuring openconnect\033[0m\n'
	@mkdir -p $(OC_BUILD)
	@if [ ! -f $(OC_SRC)/configure.ac ]; then \
		printf 'error: no openconnect source at %s\n' '$(OC_SRC)'; \
		printf '       run: git submodule update --init --recursive\n'; \
		exit 1; \
	fi
	@if [ ! -x $(OC_SRC)/configure ]; then \
		(cd $(OC_SRC) && PATH="$(GETTEXT_BIN):$$PATH" ./autogen.sh); \
	fi
	@cd $(OC_BUILD) && PATH="$(GETTEXT_BIN):$$PATH" PKG_CONFIG_PATH="$(PKG_PATH)" \
		$(OC_SRC)/configure --prefix="$$PWD/../oc-root" \
			--with-vpnc-script=/opt/etc/vpnc-script --disable-nls

$(OC_BIN): $(OC_BUILD)/Makefile
	@printf '\033[1m==> building openconnect\033[0m\n'
	@cd $(OC_BUILD) && PATH="$(GETTEXT_BIN):$$PATH" $(OC_GIT_ENV) \
		$(MAKE) -j$$(sysctl -n hw.ncpu) >/dev/null
	@cd $(OC_BUILD) && PATH="$(GETTEXT_BIN):$$PATH" $(OC_GIT_ENV) \
		$(MAKE) install >/dev/null
	@printf '    %s\n' "$$($(OC_BIN) --version | head -1)"

# The C shim includes openconnect.h directly, so the built header is copied in
# beside it rather than fiddling with include paths.
SHIM_HEADER := Sources/COpenConnect/include/openconnect.h

$(SHIM_HEADER): $(OC_BIN)
	@cp $(OC_ROOT)/include/openconnect.h $@

openconnect: $(OC_BIN) $(SHIM_HEADER)

# ---------------------------------------------------------------- vpnc-script

$(VPNC_SCRIPT):
	@Scripts/fetch-vpnc-script.sh $(VPNC_SCRIPT)

vpnc-script: $(VPNC_SCRIPT)

# ---------------------------------------------------------------------- icon

$(ICNS): Scripts/make-icon.swift
	@printf '\033[1m==> drawing icon\033[0m\n'
	@rm -rf $(ICONSET)
	@swift Scripts/make-icon.swift $(ICONSET) >/dev/null
	@iconutil -c icns $(ICONSET) -o $(ICNS)

icon: $(ICNS)

# --------------------------------------------------------------------- swift

swift: $(SHIM_HEADER)
	@printf '\033[1m==> building Swift targets (%s)\033[0m\n' '$(SWIFT_CONF)'
	@swift build -c $(SWIFT_CONF) 2>&1 | grep -vE "^warning: '(macos-gui|Ocelot)'" || true

test: $(SHIM_HEADER)
	@printf '\033[1m==> running tests\033[0m\n'
	@swift test 2>&1 | grep -E "error:|warning: .*(unused|never)|Executed [0-9]+ tests" || true

# --------------------------------------------------------------------- bundle

app: swift $(OC_BIN) $(SHIM_HEADER) $(VPNC_SCRIPT) $(ICNS)
	@printf '\033[1m==> assembling %s\033[0m\n' '$(APP_NAME).app'
	@rm -rf $(APP)
	@mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources \
		$(CONTENTS)/Library/LaunchDaemons $(CONTENTS)/Frameworks

	@cp $(SWIFT_BIN)/Ocelot $(CONTENTS)/MacOS/Ocelot
	@cp $(SWIFT_BIN)/OcelotHelper $(CONTENTS)/MacOS/OcelotHelper
	@cp $(VPNC_SCRIPT) $(CONTENTS)/Resources/vpnc-script
	@chmod 755 $(CONTENTS)/Resources/vpnc-script
	@cp $(ICNS) $(CONTENTS)/Resources/$(APP_NAME).icns

	@sed -e 's|__VERSION__|$(VERSION)|' -e 's|__BUILD__|$(BUILD)|' \
		-e 's|__MIN_MACOS__|$(MIN_MACOS)|' \
		-e 's|__UPDATE_FEED_URL__|$(UPDATE_FEED_URL)|' \
		Resources/App/Info.plist > $(CONTENTS)/Info.plist

	@python3 -c 'import sys; \
		t = open("Resources/Helper/launchd.plist.in").read(); \
		t = t.replace("__CLIENT_REQUIREMENT__", sys.argv[1]); \
		t = t.replace("__ALLOW_UNSAFE__", "0"); \
		open(sys.argv[2], "w").write(t)' \
		'$(CLIENT_REQUIREMENT)' \
		'$(CONTENTS)/Library/LaunchDaemons/$(HELPER_ID).plist'

	@Scripts/bundle-dylibs.sh $(APP)
	@Scripts/make-licenses.sh $(APP) '$(SOURCE_URL)'
	@# The bundled Homebrew dylibs may require a newer macOS than Ocelot's own
	@# code does; the bundle can only run where all of it can.
	@MIN=$$(Scripts/effective-min-macos.sh $(APP) $(MIN_MACOS)); \
		/usr/libexec/PlistBuddy -c "Set :LSMinimumSystemVersion $$MIN" \
			$(CONTENTS)/Info.plist >/dev/null; \
		printf '    minimum macOS: %s\n' "$$MIN"
	@$(MAKE) --no-print-directory sign
	@printf '\033[1m==> %s ready\033[0m (signing: %s)\n' '$(APP)' '$(SIGN_KIND)'

# Sign inside out: dylibs, then the nested executables, then the bundle.
sign:
	@printf '\033[1m==> signing (%s)\033[0m\n' '$(SIGN_KIND)'
	@for lib in $(CONTENTS)/Frameworks/*.dylib; do \
		[ -f "$$lib" ] || continue; \
		codesign --force $(TIMESTAMP) --options runtime \
			--sign '$(SIGN_ID)' "$$lib" >/dev/null 2>&1 || \
			{ printf 'error: could not sign %s\n' "$$lib"; exit 1; }; \
	done
	@codesign --force $(TIMESTAMP) --options runtime \
		--entitlements $(HELPER_ENTITLEMENTS) \
		--identifier '$(HELPER_ID)' \
		--sign '$(SIGN_ID)' $(CONTENTS)/MacOS/OcelotHelper
	@codesign --force $(TIMESTAMP) --options runtime \
		--entitlements $(APP_ENTITLEMENTS) \
		--identifier '$(BUNDLE_ID)' \
		--sign '$(SIGN_ID)' $(APP)
	@codesign --verify --deep --strict $(APP) && printf '    signature OK\n'

run: app
	@printf '\033[1m==> launching\033[0m\n'
	@open $(APP)

install: app
	@printf '\033[1m==> installing to /Applications\033[0m\n'
	@rm -rf /Applications/$(APP_NAME).app
	@cp -R $(APP) /Applications/
	@printf '    /Applications/%s.app\n' '$(APP_NAME)'

# ------------------------------------------------------- helper, without a cert
#
# SMAppService refuses to register an ad-hoc signed daemon, so for development
# the helper is bootstrapped into launchd by hand. `make install-helper-dev`
# needs sudo and points launchd straight at the built bundle.

install-helper-dev: app
	@printf '\033[1m==> installing helper for development\033[0m\n'
	@APP_ABS="$$(cd $(APP) && pwd)"; \
	python3 -c 'import plistlib, sys; \
		app = sys.argv[1]; \
		p = plistlib.load(open(app + "/Contents/Library/LaunchDaemons/$(HELPER_ID).plist", "rb")); \
		p.pop("BundleProgram", None); \
		p["Program"] = app + "/Contents/MacOS/OcelotHelper"; \
		p["EnvironmentVariables"]["OCELOT_ALLOW_UNSAFE_PATHS"] = "1"; \
		plistlib.dump(p, open("$(BUILD_DIR)/$(HELPER_ID).dev.plist", "wb"))' "$$APP_ABS"
	@sudo cp $(BUILD_DIR)/$(HELPER_ID).dev.plist /Library/LaunchDaemons/$(HELPER_ID).plist
	@sudo chown root:wheel /Library/LaunchDaemons/$(HELPER_ID).plist
	@sudo chmod 644 /Library/LaunchDaemons/$(HELPER_ID).plist
	@sudo launchctl bootout system/$(HELPER_ID) 2>/dev/null || true
	@sudo launchctl bootstrap system /Library/LaunchDaemons/$(HELPER_ID).plist
	@printf '    helper registered; log: /var/log/ocelot-helper.log\n'

uninstall-helper-dev:
	@sudo launchctl bootout system/$(HELPER_ID) 2>/dev/null || true
	@sudo rm -f /Library/LaunchDaemons/$(HELPER_ID).plist
	@printf '    helper removed\n'

clean:
	@rm -rf $(APP) $(ICONSET) $(ICNS)
	@swift package clean 2>/dev/null || true

distclean: clean
	@rm -rf $(BUILD_DIR)

# ------------------------------------------------------------------ release
#
# Gatekeeper rejects an unnotarised Developer ID app on first launch, so a
# release is: sign with a secure timestamp, wrap in a disk image, submit both to
# Apple, and staple the ticket so the check works offline.
#
# Credentials are read from a keychain profile created once with:
#   xcrun notarytool store-credentials ocelot \
#       --apple-id <you@example.com> --team-id $(TEAM_ID) --password <app-specific>

# Interactive use: a keychain profile created with `notarytool store-credentials`.
# CI: pass an App Store Connect API key instead, which needs no keychain:
#   make notarize NOTARY_ARGS='--key key.p8 --key-id $$KEY_ID --issuer $$ISSUER'
NOTARY_PROFILE ?= ocelot
NOTARY_ARGS    ?= --keychain-profile '$(NOTARY_PROFILE)'
DMG            := $(BUILD_DIR)/$(APP_NAME)-$(VERSION).dmg
DMG_STAGE      := $(BUILD_DIR)/dmg-stage

$(DMG): app
	@printf '\033[1m==> building disk image\033[0m\n'
	@rm -rf $(DMG_STAGE) $(DMG)
	@mkdir -p $(DMG_STAGE)
	@cp -R $(APP) $(DMG_STAGE)/
	@ln -s /Applications $(DMG_STAGE)/Applications
	@cp $(CONTENTS)/Resources/THIRD-PARTY-NOTICES.txt $(DMG_STAGE)/
	@hdiutil create -quiet -volname "$(APP_NAME)" -srcfolder $(DMG_STAGE) \
		-ov -format UDZO $(DMG)
	@rm -rf $(DMG_STAGE)
	@codesign --force $(TIMESTAMP) --sign '$(SIGN_ID)' $(DMG)
	@printf '    %s\n' "$(DMG)"

dmg: $(DMG)

# Seconds, and catches most of what the notary service rejects.
preflight: app
	@Scripts/preflight.sh $(APP)

# Run once. notarytool asks for an App Store Connect key or an Apple ID with an
# app-specific password, and stores it in the login keychain.
notary-setup:
	@printf '\033[1m==> storing notarisation credentials as "%s"\033[0m\n' '$(NOTARY_PROFILE)'
	@printf '    Team ID: %s\n\n' '$(TEAM_ID)'
	@xcrun notarytool store-credentials '$(NOTARY_PROFILE)' --team-id '$(TEAM_ID)'

# Credentials are checked before anything is built: a 401 after a full build and
# a disk image is several wasted minutes, and the message Apple returns does not
# say which of the three values is wrong.
notary-check:
	@printf '\033[1m==> checking notarisation credentials\033[0m\n'
	@case '$(NOTARY_ARGS)' in \
	 *--issuer*) \
		ISSUER=$$(printf '%s' '$(NOTARY_ARGS)' | sed -n 's/.*--issuer[ =]*\([^ ]*\).*/\1/p'); \
		if printf '%s' "$$ISSUER" | grep -qE '^[A-Z0-9]{10}$$'; then \
			printf '\033[31m    --issuer looks like a Team ID (%s).\033[0m\n' "$$ISSUER"; \
			printf '    It must be the issuer UUID shown above the key list in\n'; \
			printf '    App Store Connect > Users and Access > Integrations > Keys.\n'; \
			exit 1; \
		fi; \
		if ! printf '%s' "$$ISSUER" | grep -qE '^[0-9a-fA-F-]{36}$$'; then \
			printf '\033[33m    warning: --issuer is not a UUID: %s\033[0m\n' "$$ISSUER"; \
		fi; \
		;; \
	 esac
	@if xcrun notarytool history $(NOTARY_ARGS) --output-format json >/dev/null 2>&1; then \
		printf '    credentials accepted\n'; \
	 else \
		printf '\033[31m    Apple rejected these credentials.\033[0m\n'; \
		xcrun notarytool history $(NOTARY_ARGS) 2>&1 | sed 's/^/    /' | head -4; \
		printf '\n    Most common causes, in order:\n'; \
		printf '      1. The key is an *Individual* key. notarytool needs a Team key.\n'; \
		printf '      2. --issuer is the Team ID rather than the issuer UUID.\n'; \
		printf '      3. The key lacks the Developer role.\n'; \
		printf '      4. The .p8 was re-downloaded; Apple only serves it once.\n'; \
		exit 1; \
	 fi

notarize: notary-check preflight $(DMG)
	@if [ '$(SIGN_ID)' = '-' ]; then \
		printf 'error: notarisation needs a Developer ID; this build is ad-hoc\n'; \
		exit 1; \
	fi
	@printf '\033[1m==> submitting to Apple (a few minutes)\033[0m\n'
	@set -e; \
	 RESULT=$$(xcrun notarytool submit $(DMG) $(NOTARY_ARGS) --wait --output-format json); \
	 ID=$$(printf '%s' "$$RESULT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))'); \
	 STATUS=$$(printf '%s' "$$RESULT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))'); \
	 printf '    submission %s: %s\n' "$$ID" "$$STATUS"; \
	 if [ "$$STATUS" != "Accepted" ]; then \
		printf '\033[1m==> notary log\033[0m\n'; \
		xcrun notarytool log "$$ID" $(NOTARY_ARGS) 2>&1 | sed 's/^/    /'; \
		printf '\033[31mnot accepted; nothing was stapled\033[0m\n'; \
		exit 1; \
	 fi
	@printf '\033[1m==> stapling\033[0m\n'
	@xcrun stapler staple $(DMG)
	@$(MAKE) --no-print-directory verify-release

# What a user's Mac will check on first launch.
verify-release:
	@printf '\033[1m==> verifying\033[0m\n'
	@spctl -a -t open --context context:primary-signature -vv $(DMG) 2>&1 | sed 's/^/    /'
	@xcrun stapler validate $(DMG) 2>&1 | sed 's/^/    /'

release: notarize dist
	@printf '\033[1m==> %s is ready to ship\033[0m\n' '$(DIST_DIR)'

# ---------------------------------------------------------------- publishing
#
# Everything that gets uploaded, in one directory: the disk image, the licence
# notices, checksums, and the manifest the app polls. Works the same whether the
# files end up on the company site or attached to a GitHub release — only
# UPDATE_FEED_URL and DOWNLOAD_BASE_URL differ.

DIST_DIR        := $(BUILD_DIR)/dist
DOWNLOAD_BASE_URL ?= https://github.com/mraliscoder/OcelotVPN/releases/download/v$(VERSION)
RELEASE_NOTES_URL ?= https://github.com/mraliscoder/OcelotVPN/releases/tag/v$(VERSION)

dist: $(DMG)
	@printf '\033[1m==> staging release files\033[0m\n'
	@rm -rf $(DIST_DIR) && mkdir -p $(DIST_DIR)
	@cp $(DMG) $(DIST_DIR)/
	@cp $(CONTENTS)/Resources/THIRD-PARTY-NOTICES.txt $(DIST_DIR)/
	@cd $(DIST_DIR) && shasum -a 256 *.dmg > SHA256SUMS
	@SHA=$$(shasum -a 256 $(DMG) | cut -d' ' -f1); \
	 MIN=$$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' \
		$(CONTENTS)/Info.plist); \
	 printf '{\n' > $(DIST_DIR)/updates.json; \
	 printf '  "version": "%s",\n' '$(VERSION)' >> $(DIST_DIR)/updates.json; \
	 printf '  "build": "%s",\n' '$(BUILD)' >> $(DIST_DIR)/updates.json; \
	 printf '  "minimumSystemVersion": "%s",\n' "$$MIN" >> $(DIST_DIR)/updates.json; \
	 printf '  "url": "%s/%s",\n' '$(DOWNLOAD_BASE_URL)' "$$(basename $(DMG))" \
		>> $(DIST_DIR)/updates.json; \
	 printf '  "sha256": "%s",\n' "$$SHA" >> $(DIST_DIR)/updates.json; \
	 printf '  "notes": "%s"\n' '$(RELEASE_NOTES_URL)' >> $(DIST_DIR)/updates.json; \
	 printf '}\n' >> $(DIST_DIR)/updates.json
	@if [ -z '$(UPDATE_FEED_URL)' ]; then \
		printf '    \033[33mnote:\033[0m built without UPDATE_FEED_URL, so this\n'; \
		printf '          build will not check for updates. Set it for releases.\n'; \
	fi
	@ls -1 $(DIST_DIR) | sed 's/^/    /'
	@printf '    upload these; updates.json belongs at %s\n' '$(UPDATE_FEED_URL)'
