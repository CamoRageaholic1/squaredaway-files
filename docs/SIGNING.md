# Signing, notarizing and packaging SquaredAway Files

Status: DRAFT. `scripts/package.sh` has been parsed for syntax and has **not been run**. Nothing is signed, notarized or packaged until the owner signs off (`docs/OWNER_DECISIONS.md`). No certificate name, password, key or token is in the repo, and none may ever be put in the repo, the board or Notion.

## What this produces

A Developer ID signed, notarized and stapled `SquaredAway Files.app` inside a signed, notarized and stapled `SquaredAway Files.dmg`, for distribution outside the App Store. The app keeps the sandbox: the signing entitlements are exactly the three in `Resources/SquaredAwayFiles-sandbox.entitlements` (app sandbox, user-selected read-write, app-scope bookmarks), plus the hardened runtime. A Developer ID build with these entitlements needs no provisioning profile, because none of the three is a restricted entitlement.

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

Check out the commit named in the owner's sign-off first (`git checkout <sha>`), then:

```
scripts/package.sh --identity "Developer ID Application: <Name> (<TEAMID>)" \
                   --profile "<profile name>" --commit <sha> --owner-signoff
```

Add `--dry-run` first to see every command without running one (no keychain, no network, no files). Other options: `--out DIR` (default `.build/package`, which git ignores), `--no-build` (use the release bundle already built).

The script refuses to start unless: `--owner-signoff` is given; `--commit` names the commit that is checked out (HEAD must start with it, so a later commit can never be notarized by mistake); the identity starts with `Developer ID Application:` and is a valid identity in the keychain; Sources, Resources, scripts and Package.swift have no uncommitted change; `notarytool` accepts the profile (a read-only history request to Apple); and `--out` holds no earlier package. The DMG step has no overwrite flag, so an existing image is an error.

## What it does, in order

1. Builds the release bundle with `scripts/bundle.sh --build --sandbox` (unless `--no-build`), and refuses a bundle that is the sandbox test variant or contains the dev driver.
2. Copies the app into `--out` and signs it: `codesign --force --timestamp --options runtime --entitlements Resources/SquaredAwayFiles-sandbox.entitlements --sign <identity>`. The secure timestamp and the hardened runtime are what notarization demands. No `--deep`: the app has no nested code. No `get-task-allow`.
3. Verifies the signature: strict verify, the `runtime` flag, a `Developer ID Application` authority, a timestamp, a team identifier, and exactly the three entitlements.
4. Zips the app with `ditto` and notarizes it: `xcrun notarytool submit ... --keychain-profile <profile> --wait --output-format json`. It continues only on `Accepted`. Otherwise it fetches the notary's log into `--out/logs` and stops.
5. Staples the ticket to the app (`xcrun stapler staple`) and validates it.
6. Makes the DMG with `hdiutil create` from a folder holding the app and a link to `/Applications`.
7. Signs the DMG, then notarizes and staples it the same way.
8. Checks what Gatekeeper checks: `spctl --assess --type execute` on the app, `spctl --assess --type open --context context:primary-signature` on the DMG, `xcrun stapler validate` on both, and the same checks on the app inside the mounted DMG (opened read-only and detached again).
9. Prints the DMG path, the commit and its SHA-256.

## What the script does not do, and what is left for a person

- **Tag and sign-off.** The script checks that HEAD is the commit you name, not that this commit is the one the gate passed or the one the owner signed. Take the commit from the owner's sign-off (`docs/OWNER_DECISIONS.md`) and the tag, and record the DMG's SHA-256.
- **A second Mac.** Gatekeeper judges a downloaded file by its quarantine flag. Copy the DMG to another Mac through a download (AirDrop or a web link, not a plain file copy), open it, drag the app out, open it, and confirm there is no "unidentified developer" or "cannot be checked for malware" dialog, and that adding a folder, a preview and an undo work in the sandbox.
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
- The script writes only inside `--out` and never overwrites or deletes anything of yours. Two things to know: the build step runs `scripts/bundle.sh`, which replaces the bundle at `.build/local/SquaredAway Files.app`; and the mounted DMG is opened read-only and detached at the end, and if the detach fails the script says so and names the command to eject it.
- The printed commands and a copied terminal transcript contain the identity name (which includes the Team ID) and the profile name. Keep that output off the board and out of Notion.
