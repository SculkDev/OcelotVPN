# Publishing OcelotVPN

This directory is the whole product. In the standalone repository it becomes the
repository root, with openconnect pinned as a submodule.

## First push

```sh
cd macos-gui
git init -b main
git submodule add https://gitlab.com/openconnect/openconnect vendor/openconnect
git -C vendor/openconnect checkout v9.21          # pin a release, not a moving branch
git add .
git commit -m "Ocelot: a macOS front end for OpenConnect"
git remote add origin https://github.com/mraliscoder/OcelotVPN
git push -u origin main
```

`make` finds openconnect at `vendor/openconnect` automatically. Inside the
openconnect checkout it still prefers `..`, so development here keeps working
without the submodule.

## Repository settings

- **Environment `release`** — Settings → Environments → New. Add a required
  reviewer. Only the release workflow uses it, and only tags can start it.
- **Secrets** — set these on the `release` environment, not repository-wide, so
  only the gated release job can read them.

  `Scripts/prepare-secrets.sh` prepares the two encoded ones. It copies each
  value to the clipboard and never prints it, writes it to shell history, or
  leaves it on disk:

  ```sh
  ./Scripts/prepare-secrets.sh check                                  # what is set up
  ./Scripts/prepare-secrets.sh identity                               # DEVELOPER_ID_P12_BASE64
  ./Scripts/prepare-secrets.sh notary-key ~/Downloads/AuthKey_XXX.p8  # NOTARY_KEY_P8_BASE64
  ```

  | Secret | Where it comes from |
  | --- | --- |
  | `DEVELOPER_ID_P12_BASE64` | `prepare-secrets.sh identity` — macOS will ask permission to export the private key |
  | `DEVELOPER_ID_P12_PASSWORD` | The password you choose during that export |
  | `NOTARY_KEY_P8_BASE64` | `prepare-secrets.sh notary-key <file>` |
  | `NOTARY_KEY_ID` | The `XXXX` in `AuthKey_XXXX.p8` |
  | `NOTARY_ISSUER_ID` | The issuer UUID above the key list in App Store Connect |

### If notarisation returns 401

`make notary-check` validates the credentials in seconds, before anything is
built, and the release workflow runs it first for the same reason. Apple's
message — *"HTTP status code: 401. Unauthenticated"* — does not say which of the
three values is wrong. In order of likelihood:

1. **The key is an Individual key.** notarytool only accepts a **Team** key.
   This is the single most common cause and the error looks identical.
2. **`NOTARY_ISSUER_ID` holds the Team ID** (`9K5384VR7H`) instead of the issuer
   UUID (`57246542-96fe-…`). They are different things, and plenty of
   documentation conflates them. `make notary-check` rejects this outright.
3. **The key lacks the Developer role.**
4. **The `.p8` is not the one that matches the key ID** — Apple serves the file
   once, so a re-created key means a new ID and a new issuer pairing.

### Getting the notarisation key

App Store Connect → **Users and Access** → **Integrations** → **Keys** →
**Team Keys** → generate a key with the **Developer** role.

Two things worth knowing: an *Individual* key cannot notarise — it must be a
Team key — and Apple lets you download the `.p8` exactly once. An API key is
used rather than an Apple ID and app-specific password because it is scoped to
one purpose, can be revoked on its own, and does not unlock an Apple account.

## Notarising locally first

Worth doing before the first tag: a rejection found by CI costs a full build and
several minutes of waiting, and the reason is not always obvious.

```sh
make notary-setup     # once; stores credentials in the login keychain
make preflight        # seconds — catches most rejections before submitting
make notarize         # builds the dmg, submits, staples, verifies
```

`make preflight` checks what the notary service checks and what it does not tell
you clearly: a Developer ID signature rather than ad-hoc, the hardened runtime,
a *secure* timestamp rather than a local clock reading, no debug entitlement, no
disabled library validation, every nested binary signed, one team identifier
throughout, and no Homebrew paths left in the helper.

If a submission is not accepted, `make notarize` fetches and prints the notary
log automatically and staples nothing. Apple's bare "Invalid" is otherwise close
to useless, and the detail only lives in that log.

`make notary-setup` accepts either an App Store Connect key or an Apple ID with
an app-specific password — the latter is quicker for a first local run, and CI
uses the key form through `NOTARY_ARGS`.

## Cutting a release

```sh
git tag v1.0.1 && git push origin v1.0.1
```

The workflow builds, signs with a secure timestamp, notarises, staples, and
attaches the disk image, `SHA256SUMS`, `THIRD-PARTY-NOTICES.txt` and
`updates.json` to the GitHub release.

Nothing to do afterwards. Installed copies poll

```
https://github.com/mraliscoder/OcelotVPN/releases/latest/download/updates.json
```

and GitHub redirects that to whichever release is currently marked latest, so
the manifest publishes itself. Two consequences worth knowing: a release marked
**pre-release** is skipped by `/releases/latest`, which is a convenient way to
ship a build without offering it to everyone; and if you delete the newest
release, clients fall back to the one before it.

Serving the manifest from your own site instead is only a change of
`UPDATE_FEED_URL`.

## Why the workflows are split

`test.yml` runs on pull requests and holds no secrets. `release.yml` holds the
signing identity and runs only on a tag push, behind an environment gate. In a
public repository anyone can open a pull request, and a workflow that exposed
secrets to fork code would hand over the ability to sign software as you.
