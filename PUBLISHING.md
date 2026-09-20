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
- **Secrets** (on the `release` environment, not repository-wide):

  | Secret | How to produce it |
  | --- | --- |
  | `DEVELOPER_ID_P12_BASE64` | Export the Developer ID Application identity from Keychain Access as `.p12`, then `base64 -i identity.p12 \| pbcopy` |
  | `DEVELOPER_ID_P12_PASSWORD` | The password chosen during that export |
  | `NOTARY_KEY_P8_BASE64` | App Store Connect → Users and Access → Integrations → Keys. `base64 -i AuthKey_XXXX.p8 \| pbcopy` |
  | `NOTARY_KEY_ID` | The key's ID, shown next to it |
  | `NOTARY_ISSUER_ID` | The issuer UUID on the same page |

  An App Store Connect key is used rather than an Apple ID password: it is
  scoped, revocable, and does not unlock an Apple account.

## Cutting a release

```sh
git tag v1.0.1 && git push origin v1.0.1
```

The workflow builds, signs with a secure timestamp, notarises, staples, and
attaches the disk image, `SHA256SUMS`, `THIRD-PARTY-NOTICES.txt` and
`updates.json` to the GitHub release.

Afterwards, commit the new `updates.json` to `main` — that is the file installed
copies poll, and the workflow points them at
`raw.githubusercontent.com/<owner>/<repo>/main/updates.json`. Serving it from
your own site instead only means changing `UPDATE_FEED_URL`.

## Why the workflows are split

`test.yml` runs on pull requests and holds no secrets. `release.yml` holds the
signing identity and runs only on a tag push, behind an environment gate. In a
public repository anyone can open a pull request, and a workflow that exposed
secrets to fork code would hand over the ability to sign software as you.
