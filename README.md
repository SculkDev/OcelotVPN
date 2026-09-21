# Ocelot

A small, friendly macOS front end for [OpenConnect](https://www.infradead.org/openconnect/).

Ocelot lives in the menu bar, dials any of the protocols openconnect supports
(AnyConnect, GlobalProtect, Pulse, F5, FortiGate, Juniper NC, Array), and shows
you what the tunnel is doing while it is up. It drives the `openconnect` binary
built from the source tree this directory sits in.

```
macos-gui/
├── Sources/
│   ├── COpenConnect/    C shim over libopenconnect (the variadic-callback bridge)
│   ├── OcelotKit/       shared types, exchanged between the two processes
│   ├── OcelotSession/   the in-process VPN engine and auth-form bridge (unit tested)
│   ├── OcelotHelper/    privileged launchd daemon, XPC server
│   └── Ocelot/          the SwiftUI app
├── Resources/           Info.plist, entitlements, launchd plist template
├── Scripts/             icon renderer, vpnc-script fetch, dylib bundler
└── Tests/
```

## Building

Requires Xcode 15 or newer and Homebrew.

```sh
brew install autoconf automake libtool pkg-config gnutls libxml2 gettext
make app       # builds openconnect, fetches vpnc-script, assembles Ocelot.app
make run       # …and launches it
make test      # unit tests for the output parser and session driver
```

`make app` builds libopenconnect from `..` with GnuTLS, downloads the canonical
`vpnc-script`, renders the app icon, and assembles a self-contained
`.build/Ocelot.app`. libopenconnect and the GnuTLS stack are copied into
`Contents/Frameworks` and relinked, so the bundle runs on a Mac without
Homebrew. `LSMinimumSystemVersion` is stamped from the highest minimum among the
binaries actually shipped — the Homebrew bottles usually require a newer macOS
than Ocelot's own code does, and the bundle can only run where all of it can.

## The privileged helper

openconnect needs root to create the `utun` interface and rewrite routes.
Rather than run the whole GUI as root, Ocelot ships a small launchd daemon
(`OcelotHelper`) that owns the openconnect process and talks to the app over
XPC. The app never has elevated privileges.

**With a Developer ID** (the supported path): `make app` signs the app and the
helper with your identity and pins the helper's client requirement to your Team
ID. Launch Ocelot and press **Install helper** — macOS asks you to approve it
once under *Login Items & Extensions*, and `SMAppService` does the rest.

**Without a signing identity**, `SMAppService` refuses to register an ad-hoc
signed daemon. Use the development path instead:

```sh
make install-helper-dev     # asks for sudo, bootstraps the helper by hand
make uninstall-helper-dev   # removes it again
```

That variant also sets `OCELOT_ALLOW_UNSAFE_PATHS=1`, which is what lets the
helper run binaries from your build directory. A real install never sets it.

### What stops anything else from using the helper

The helper runs as root and launches a binary path the caller hands it, so both
ends are checked:

- The XPC listener sets a code-signing requirement on incoming connections
  (`NSXPCConnection.setCodeSigningRequirement`), generated at build time from
  your Team ID. Only Ocelot itself can connect.
- Before launching anything, the helper insists that `openconnect` and
  `vpnc-script` live inside one app bundle whose signature satisfies that same
  requirement, checked with `SecStaticCodeCheckValidity` including nested code
  and sealed resources. Swapping out `vpnc-script` — a shell script that runs as
  root — invalidates the bundle seal and the connection is refused.

Secrets (passwords, token seeds) live in the login keychain, keyed by profile,
and are passed to openconnect over its stdin rather than on the command line.

## How it runs openconnect

Ocelot links **libopenconnect** and runs the VPN session inside the helper
process. There is no `openconnect` child process and nothing is parsed out of a
terminal stream.

The library is built from the source tree this directory sits in, and reached
through a small C shim (`Sources/COpenConnect`) that exists for one reason:
openconnect's progress callback is a C variadic function, which Swift cannot
implement. The shim formats the message and forwards it to a plain callback.

| libopenconnect | what Ocelot does with it |
| --- | --- |
| `process_auth_form` → `struct oc_auth_form` | every input's type, name and label, plus the server's `banner`, `message` and `error` as separate fields |
| `progress` callback with `PRG_ERR`/`PRG_INFO`/`PRG_DEBUG` | log severity, first-hand |
| `validate_peer_cert` + `openconnect_check_peer_cert_hash` | certificate trust, matched against the pins saved on the profile |
| `openconnect_set_stats_handler` → `struct oc_stats` | the throughput graph |
| `openconnect_get_ip_info` | addresses, MTU, and the DNS servers and domain the server pushed |
| `openconnect_get_ifname` / `_cstp_cipher` / `_dtls_cipher` | interface and transport details |
| `openconnect_setup_cmd_pipe` + `OC_CMD_CANCEL` | disconnect, without signals |

Everything in that table used to be inferred. The subprocess version had to
recognise prompts by watching for a dangling stderr fragment that ended in a
colon and stayed dangling for 350ms; classify log severity by looking for words
like "failed"; separate the server's text from openconnect's by passing
`--timestamp` and checking which lines lacked the prefix; and poll `SIGUSR1` to
get a line of statistics to regex. None of that exists any more, and neither do
the tests that covered it — `AuthFormBridgeTests` builds real `oc_auth_form`
structures instead and checks what the user is actually asked.

The session runs on its own thread, because libopenconnect is not thread safe
and `openconnect_mainloop` blocks. The one exception is the command pipe, which
exists so another thread can interrupt the loop. `process_auth_form` is called
on that thread and must block until the user answers, so it publishes the
question over XPC and waits on a semaphore; cancelling releases it.

vpnc-script is still an external file — the library runs it to configure routes
and DNS — and remains the only path the helper validates before use.

## Why the shell is AppKit

The views are SwiftUI, but the menu bar item, the popover and the window are
created in AppKit, and `App` carries only an unused `Settings` scene (closed at
launch) because SwiftUI requires one. Two reasons:

- `MenuBarExtra` drew the icon from a SwiftUI view, whose palette colours
  resolve against the *app's* appearance rather than the menu bar's. On some
  wallpapers the cat was painted almost exactly its background colour and was
  invisible — the status item was there, correctly positioned and 34pt tall,
  just unreadable. The icon is now a Core Graphics **template** image: it has no
  colour of its own, macOS masks it, and contrast is guaranteed in light mode,
  dark mode and over any desktop picture. State is carried by shape — outlined
  head when idle, filled when connected, a dot when busy, a bar when there is a
  problem. `Scripts`-free review renders land in `menubar-icons.png`, drawn over
  both black and white so a vanishing icon is obvious.
- A SwiftUI `Window` scene can only be opened via `openWindow`, which does not
  exist outside a view. Ocelot's window is opened from the menu bar item, from a
  reopen event, and when the server asks a question; owning an `NSWindow` makes
  all three the same code path.

Auth prompts are presented by the window, never the popover: a popover closes on
the first click elsewhere, which would take a half-typed password with it. When
a prompt arrives the window comes forward, and the popover shows a short
hand-off card instead.

## Disconnecting

Disconnecting writes `OC_CMD_CANCEL` to the library's command pipe, which makes
openconnect call the protocol's `vpn_close_session` before tearing anything
down — a CSTP BYE packet for AnyConnect, an HTTP logout for F5, Fortinet,
Juniper and Array. Ocelot watches the log for that confirmation and warns if the
session ends without it, because a half-finished teardown looks exactly like a
clean one while the session stays counted as active on the server. There are no
signals and no kill escalation any more: the session is a thread in the helper,
not a child process.

Quitting the app while a tunnel is up disconnects first and waits for the
logout, rather than orphaning the session. Closing the window does not quit:
Ocelot returns to the menu bar.

## DNS

openconnect hands the DNS servers it was given to vpnc-script and never logs
them, so a failure to apply them is invisible: the tunnel comes up, traffic
routes, and no name resolves. After connecting, Ocelot reads
`State:/Network/Service/<tundev>/DNS` back out of the dynamic store and reports
what actually landed — including a warning when nothing did.

It also surfaces the **split-DNS** case, which is the usual complaint. When the
server pushes a default domain, vpnc-script registers the VPN's resolver with
`SupplementalMatchDomains`, so macOS consults it *only* for that domain;
internal hosts in any other zone fall through to your normal resolver and fail.
Each profile therefore has a DNS setting under **Advanced**:

- **Split (as the server asks)** — vpnc-script's behaviour, unchanged.
- **Send all DNS through the VPN** — after connecting, the helper drops
  `SupplementalMatchDomains` from the tunnel's resolver entry so it becomes the
  default for every lookup. vpnc-script removes the whole key on disconnect, so
  there is nothing to undo.

## Versioning across the two processes

The app and helper are separate binaries and launchd keeps an older helper alive
until it idles out, so the two can briefly disagree about the JSON they
exchange. Swift's synthesised `Decodable` treats a missing key as a hard error,
which would silently drop every event — so `ConnInfo`, `PromptRequest`,
`LogEntry`, `ConnectRequest` and `Profile` all decode defensively with
`decodeIfPresent`. `Profile` matters most: it is read from disk, and a strict
decoder would empty the user's profile list the first time a field is added.
`OcelotIDs.helperVersion` is bumped whenever the surface or behaviour changes.
A helper from an earlier build stays resident for as long as the app holds a
connection, so a rebuild would never take over; when the app sees a mismatch and
no tunnel is up, it asks the old daemon to exit and launchd starts the current
one on the next connect.

## Reviewing the design

Three capture modes exist so the UI can be checked without clicking through it
(the third writes `menubar-icons.png`, drawn over black and white):

```sh
OCELOT_RENDER_DIR=/tmp/shots  .build/out/Products/Debug/Ocelot   # mascots, popover, sheets
OCELOT_CAPTURE_DIR=/tmp/shots .build/out/Products/Debug/Ocelot   # real window, every pane
```

## Shipping a build

```sh
xcrun notarytool store-credentials ocelot \
    --apple-id <you@example.com> --team-id <TEAM> --password <app-specific-password>
make release            # app -> signed dmg -> notarised -> stapled -> verified
```

`make release` signs with a **secure timestamp** (Apple's notary service rejects
anything signed with `--timestamp=none`), wraps the app in a disk image
alongside the third-party notices, submits it, staples the ticket so Gatekeeper
works offline, and then runs the same checks a user's Mac will run
(`spctl --context context:primary-signature` and `stapler validate`).

The disk image is styled: generated background artwork, a window that opens at
a fixed size, and the two icons already positioned with an arrow between them.
That layout lives in the volume's `.DS_Store`, written by `dmgbuild` rather than
by Finder — Finder is the traditional route, but on recent macOS it frequently
writes nothing when driven by AppleScript, and it is unreachable from a CI
runner with no login session, so it cannot produce a release at all. `dmgbuild`
is installed into `.build/dmgvenv` on first use and needs neither.

`Scripts/make-dmg-background.swift` draws the background at 1x and 2x and
combines them into a multi-resolution TIFF; the icon positions live in both that
script and `Resources/dmg/settings.py`, and have to agree or the arrow points at
nothing.

`make dist` stages everything that gets uploaded into `.build/dist/`: the disk
image, the licence notices, `SHA256SUMS`, and `updates.json` — a small manifest
the app polls once a day to tell the user a newer version exists. It never
installs anything itself; Ocelot owns a privileged helper, and replacing that
silently is a bigger promise than a VPN client needs to make. Point the build at
wherever the files will live:

```sh
make release \
    UPDATE_FEED_URL=https://ocelot.example.com/updates.json \
    DOWNLOAD_BASE_URL=https://github.com/<owner>/<repo>/releases/download/v1.0.0
```

A build without `UPDATE_FEED_URL` simply does not check for updates, and says so
at the end of `make dist`.

`Contents/Resources/THIRD-PARTY-NOTICES.txt` is generated from the dylibs
actually bundled, and the build fails if a new dependency appears without a
licence entry. This is a distribution requirement, not a courtesy: Ocelot links
OpenConnect (LGPL 2.1) and carries GnuTLS, GMP, libidn2 and libunistring, some
of which are LGPL v3. They are shipped as unmodified shared libraries so they
can be replaced, and the notices carry the written offer of source.

Settings has an **Uninstall Ocelot** action. Dragging the app to the Trash is
not sufficient — it would leave a registered root launchd daemon behind.

## Known limitations

- Reconnect-on-wake and always-on behaviour are not implemented; openconnect's
  own `--reconnect-timeout` handles transient drops while the app is running.
- The mascot is deliberately static; an animated version fought with SwiftUI's
  own transitions and never started inside a sheet.
- Client certificate authentication (`--certificate`, PKCS#11, TPM) is not
  exposed in the UI yet. Such flags can be added per profile under
  **Advanced → Extra flags**, which are passed to openconnect verbatim.
- **macOS 26 or newer.** Apple silicon only is intentional, but the version
  floor is not: Ocelot's own code targets macOS 14, and it is the Homebrew
  GnuTLS bottles — built against the host SDK — that raise it. Lowering it means
  building that dependency chain from source with `MACOSX_DEPLOYMENT_TARGET`
  set. `LSMinimumSystemVersion` is stamped from what is actually shipped, so the
  bundle never claims more than it can do.
- Updates are announced, not installed.
- SAML and other browser-based logins are not implemented; libopenconnect
  exposes `openconnect_set_webview_callback` for this.

## Licence

Ocelot is released under the **GNU Lesser General Public License, version 2.1 or
later** — the same licence as OpenConnect, which it links. See `LICENSE`.

OpenConnect is © its authors. `vpnc-script`, fetched at build time from the
[vpnc-scripts](https://gitlab.com/openconnect/vpnc-scripts) project, is GPL v2
or later and is shipped verbatim in the bundle. The licences of everything
carried inside a build are listed in `THIRD-PARTY-NOTICES.txt`, generated from
the libraries actually bundled.
