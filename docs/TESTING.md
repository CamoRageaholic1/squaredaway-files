# Testing

How the suites are run in this repo, read from `Package.swift`, `scripts/test.sh`, `scripts/check.sh`, and `Tests/SquaredAwayCoreSafetyTests/write_jail.py` on 2026-11-28. This pass did not run them.

## The three suites

`Package.swift` declares three test targets. All depend on `SquaredAwayCore`. None is part of the app the user launches.

| Target | What the package says | Where it lives |
|---|---|---|
| `SquaredAwayCoreTests` | The engine test target. The package file does not name an owner. | `Tests/SquaredAwayCoreTests` |
| `SquaredAwayCoreSafetyTests` | Adversarial safety tests, written independently of the implementation. | `Tests/SquaredAwayCoreSafetyTests` |
| `SquaredAwaySecurityTests` | Security review tests. The package comment says the owner is the security reviewer. | `Tests/SquaredAwaySecurityTests` |

The status board on 2026-11-28 assigned the safety suite, `docs/SAFETY_AUDIT.md`, `docs/SAFETY_COVERAGE.md`, and `scripts/check.sh` to the fable pane. That assignment is not in `Package.swift`.

## Real folders

Fixtures go under `SQUAREDAWAY_TEST_TEMP_ROOT`. `Tests/SquaredAwayCoreTests/TestSupport.swift` throws if that variable is missing and says to run through `scripts/test.sh`. `Tests/SquaredAwayCoreSafetyTests/TestSupport.swift` throws `missingWriteJail` for the same reason, and its comment says not to widen the jail to the whole user temp folder. `Tests/SquaredAwaySecurityTests/SecuritySupport.swift` throws if the variable is missing or the directory does not exist.

A safety fixture can be built on a test-owned disk image so a Trash landing stays on that volume. The write jail itself still allows writes to the real user's `.Trash`, and it does not delete what is already there.

## The write jail

`scripts/test.sh` compiles each suite, then runs the binary through `write_jail.py`. There is no unjailed fallback. If `sandbox-exec` is missing, the jail refuses and the tests do not run.

The jail makes a directory `/private/tmp/SquaredAway-write-jail-<random>/allowed` and sets `SQUAREDAWAY_TEST_TEMP_ROOT` and `TMPDIR` to it. The sandbox allows writes only in that directory, the checkout's `.build`, the real user's `.Trash`, and `/dev`. Network is denied. A symlink from the allowed side to a denied canary is part of the probe. `SQUAREDAWAY_SAFETY_SECOND_VOLUME`, if set, has to be under `.build` or that temp root.

`scripts/test.sh` also says it must run outside any sandbox that blocks `xcrun`'s cache, and that each run builds into its own folder.

## How to run

Command Line Tools, every suite:

```sh
./scripts/test.sh
```

One suite, with the runner's own flags after `--`:

```sh
./scripts/test.sh Tests/SquaredAwayCoreTests
./scripts/test.sh Tests/SquaredAwayCoreSafetyTests -- --filter Undo
```

With Xcode, `swift test` is the other entry the script's header names. `swift test` does not go through this jail unless you arrange that yourself. The support files expect `SQUAREDAWAY_TEST_TEMP_ROOT`.

The local gate is:

```sh
./scripts/check.sh
```

That builds a release binary, refuses it if `strings` or `nm` show the debug or network markers the script lists (`SQUAREDAWAY_DEMO`, `SQUAREDAWAY_MOCK`, `URLSession`, and the other tokens in the file), bundles, and runs `scripts/smoke.sh` only when that script contains the write-jail hook. It then compiles the three suites, runs the jail's own canaries, runs each suite inside the jail, and treats an unexpected skip as a failure. It runs `Tests/SquaredAwayCoreSafetyTests/run_app_model.sh`. It reads `docs/SAFETY_AUDIT.md` and `docs/SECURITY_REVIEW.md` and fails while a High or Critical finding has no status of fixed, closed, resolved, or verified. If `Sources`, `Tests`, or `scripts` change while it runs, it fails. Its last line, when everything passed, says the pass is not permission to distribute.

```sh
./scripts/check.sh --preflight
```

That is the hygiene and severe-finding checks only. The script says it is not release evidence.

```sh
./scripts/check.sh --self-test
./scripts/check.sh --jail-self-test
```

The first exercises the gate's own parsers on synthetic data. The second runs only the jail's canaries.

`scripts/check.sh` builds only into `.build`. Its header says it does not bundle for publication and does not push. The default path does call `scripts/bundle.sh` for the local smoke bundle.
