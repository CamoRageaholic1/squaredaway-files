# Signing, notarizing and packaging SquaredAway Files

Status: DRAFT. `scripts/package.sh` has been parsed for syntax and has **not been run** (rewritten 2026-12-15 for two builds; still not run). Nothing is signed, notarized or packaged until the owner signs off (`docs/OWNER_DECISIONS.md`). No certificate name, password, key or token is in the repo, and none may ever be put in the repo, the board or Notion.

## What this produces

Two builds ship (owner, 2026-12-15). Each is a Developer ID signed, notarized and stapled app inside its own signed, notarized and stapled DMG, for distribution outside the App Store. Both go through exactly the same steps and checks; only the name and the entitlements differ.

| Build | App in the DMG | DMG and volume name | Entitlements | Folder in `--out` |
|---|---|---|---|---|
| Sandboxed | `SquaredAway Files.app` | `SquaredAway Files 0.1.0.dmg` | exactly the three in `Resources/SquaredAwayFiles-sandbox.entitlements` (app sandbox, user-selected read-write, app-scope bookmarks) | `sandboxed/` |
| Not sandboxed | `SquaredAway Files (Not Sandboxed).app` | `SquaredAway Files 0.1.0 (Not Sandboxed).dmg` | none at all | `unsandboxed/` |

Both have the hardened runtime and a secure timestamp, and neither has `get-task-allow`. Neither needs a provisioning profile: none of the three sandbox entitlements is restricted, and the other build has no entitlements. The version in the DMG name comes from `SQUAREDAWAY_VERSION` (default 0.1.0), the same variable `scripts/bundle.sh` writes into the app.

**What differs, and what does not.** Only the app's file name (what Finder and `/Applications` show) differs. Renaming the `.app` folder does not touch the signature, which seals the contents and not the folder's own name. The bundle id (`dev.camozeroday.squaredawayfiles`), the menu bar name and the window titles are the same in both, because they come from `Info.plist` and the app's `AppInfo`, which v1 freezes. The distinct file name lets both sit in `/Applications` side by side, which the first trial needs.

**They keep separate data.** The sandboxed build keeps its folders list, rule sets and undo history inside its container (`~/Library/Containers/dev.camozeroday.squaredawayfiles/Data/Library/Application Support/SquaredAway Files/`); the other build keeps them in `~/Library/Application Support/SquaredAway Files/` (`docs/PRIVACY.md`). So a run made in one build cannot be undone from the other, and a folder added in one is not listed in the other. Undo a run in the build that made it.

**The non-sandboxed build's known weakness** (accepted by the owner, 2026-12-15; `docs/SECURITY_REVIEW.md`, release notes): anyone who can write its support folder can add a folder to its list. The sandboxed build does not have it.

## One-time steps for the owner (the only steps that need a person)

1. **Get a Developer ID Application certificate, in this order, all on this Mac.** The Keychain today holds only an "Apple Development" certificate, which cannot be notarized. (a) In Keychain Access, choose Certificate Assistant, then "Request a Certificate From a Certificate Authority", and save the request to disk: this creates the private key in the login keychain, so it must be done here and first. (b) In your Apple Developer account, under Certificates, create a "Developer ID Application" certificate (the Account Holder role is needed) and upload that request. (c) Download the certificate and open it on this same Mac, so it joins its private key. A certificate downloaded without this Mac's request has no key here and cannot sign.
2. **Store the notarization login in the keychain.** The script uses a keychain profile, so no password is ever typed into a script. In Terminal, once:

   ```
   xcrun notarytool store-credentials "<profile name you choose>" --apple-id "<your Apple ID>" --team-id "<your Team ID>"
   ```

   The Team ID here must be the same team as the one in the certificate's name (the letters and digits in brackets after the name): a profile for another team is refused by the notary. It asks for an app-specific password (made at account.apple.com, under Sign-In and Security). Type it at the prompt; do not paste it anywhere else. The Apple ID and the Team ID are on that command line, so do not paste the command into the board either. `store-credentials` also accepts an App Store Connect API key (`--key`, `--key-id`, `--issuer`) in place of the Apple ID and password; the profile it makes is used the same way, because the script only ever takes a profile name.
3. **Find the exact name of the certificate:**

   ```
   security find-identity -v -p codesigning
   ```

   Use the quoted name that starts with `Developer ID Application:`.

Those two names (the identity and the profile) are the only inputs. They go on the command line and nowhere else.

## Running it (after sign-off, with the signed-off commit checked out)

Check out the commit named in the owner's sign-off first (`git checkout <sha>`), then, for both builds:

```
scripts/package.sh --identity "Developer ID Application: <Name> (<TEAMID>)" \
                   --profile "<profile name>" --commit <sha> --owner-signoff
```

Add `--dry-run` first to see every command without running one (no keychain, no network, no files). Other options: `--variant sandboxed` or `--variant unsandboxed` (package one build only; the default is `both`, sandboxed first), `--out DIR` (default `.build/package`, which git ignores), `--no-build` (use the release bundle already built; only with a single `--variant`, and the script refuses a bundle whose entitlements are not that build's).

The two builds run one after the other, never at once, and a failure in either stops the script. Packaging takes four notary submissions (each app and each DMG), so expect it to take a while. Run it only under a MACHINE slot on the board.

The script refuses to start unless: `--owner-signoff` is given; `--commit` names the commit that is checked out (HEAD must start with it, so a later commit can never be notarized by mistake); the identity starts with `Developer ID Application:` and is a valid identity in the keychain; Sources, Resources, scripts and Package.swift have no uncommitted change; `notarytool` accepts the profile (a read-only history request to Apple); and `--out` has no `sandboxed/` or `unsandboxed/` folder yet (checked for every build before anything is built). The DMG step has no overwrite flag, so an existing image is an error.

## What it does, in order (for each build)

1. Builds the release bundle with `scripts/bundle.sh` (unless `--no-build`): `--build --sandbox` for the sandboxed build, plain for the other. The release binary is the same for both, so it is compiled once, for the first build, and only re-bundled for the second. Both come out at `.build/local/SquaredAway Files.app`, so each is copied out before the next is made. It refuses a bundle that is the sandbox test variant, contains the dev driver, or has the other build's entitlements.
2. Copies the app into `--out/<build>/` under that build's name and signs it: `codesign --force --timestamp --options runtime [--entitlements Resources/SquaredAwayFiles-sandbox.entitlements] --sign <identity>`, with the entitlements file for the sandboxed build only. The secure timestamp and the hardened runtime are what notarization demands. No `--deep`: the app has no nested code. No `get-task-allow`.
3. Verifies the signature: strict verify, the `runtime` flag, a `Developer ID Application` authority, a timestamp, a team identifier, and exactly that build's entitlements (the three, or none).
4. Zips the app with `ditto` and notarizes it: `xcrun notarytool submit ... --keychain-profile <profile> --wait --output-format json`. It continues only on `Accepted`. Otherwise it fetches the notary's log into `--out/logs` and stops.
5. Staples the ticket to the app (`xcrun stapler staple`) and validates it.
6. Makes the DMG with `hdiutil create` from a folder holding the app and a link to `/Applications`.
7. Signs the DMG, then notarizes and staples it the same way.
8. Checks what Gatekeeper checks: `spctl --assess --type execute` on the app, `spctl --assess --type open --context context:primary-signature` on the DMG, `xcrun stapler validate` on both, and the same checks (plus the entitlements) on the app inside the mounted DMG (opened read-only and detached again).
9. At the end, prints the commit and, for each build, its DMG path and SHA-256.

## What the script does not do, and what is left for a person

- **Tag and sign-off.** The script checks that HEAD is the commit you name, not that this commit is the one the gate passed or the one the owner signed. Take the commit from the owner's sign-off (`docs/OWNER_DECISIONS.md`) and the tag, and record both DMGs' SHA-256.
- **A second Mac.** Gatekeeper judges a downloaded file by its quarantine flag. Copy each DMG to another Mac through a download (AirDrop or a web link, not a plain file copy), open it, drag the app out, open it, and confirm there is no "unidentified developer" or "cannot be checked for malware" dialog, and that adding a folder, a preview and an undo work. Do it for both builds: the sandboxed build has never been launched by a person.
- **Version number.** `SQUAREDAWAY_VERSION` and `SQUAREDAWAY_BUILD` (read by `scripts/bundle.sh`) set the version; the default is 0.1.0. Set them before packaging a release.
- **Updates and distribution.** There is no updater in v1. Where the DMG is hosted, and any release notes, are the owner's decision.
- **Certificate expiry.** A Developer ID certificate lasts five years. A notarized app keeps working after the certificate expires, because the notary's timestamp proves it was signed while valid, but a new build needs a new certificate.

## If something fails

- `no valid code-signing identity`: the certificate or its private key is not in the login keychain. Redo step 1 on this Mac. `security find-identity -v -p codesigning` must list it.
- `notarytool cannot use the keychain profile`: redo step 2, or check the app-specific password and the Team ID.
- `Invalid` from the notary: `--out/logs/notary-log-*.json` names the file and the reason. The usual causes are a missing secure timestamp, a missing hardened runtime, or an unsigned nested binary; the script's own verify step catches the first two before the upload.
- `spctl` says `rejected`: look at `source=` in its output. `Unnotarized Developer ID` means the stapling or the notarization did not happen; run `xcrun stapler validate` on the file.
- To look at the signature by hand: `codesign -dvvv --entitlements - "<app>"`.

## Rules for this file and the script

- No secret, no certificate name, no profile name and no Team ID is ever written into the repo or a log the script keeps, and none goes on the board or into Notion. The logs in `--out/logs` hold submission ids and the notary's verdicts, which are not secrets, and `--out` is ignored by git.
- `scripts/package.sh` is never called from `scripts/build.sh`, `scripts/bundle.sh`, `scripts/check.sh` or `scripts/test.sh`, and the gate never runs it.
- The script writes only inside `--out` and never overwrites or deletes anything of yours. Two things to know: the build step runs `scripts/bundle.sh`, which replaces the bundle at `.build/local/SquaredAway Files.app` (once per build); and the mounted DMG is opened read-only and detached at the end, and if the detach fails the script says so and names the command to eject it.
- The printed commands and a copied terminal transcript contain the identity name (which includes the Team ID) and the profile name. Keep that output off the board and out of Notion.
