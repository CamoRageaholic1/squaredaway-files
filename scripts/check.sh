#!/bin/zsh
# SquaredAway Files local verification gate. Builds only into .build; never bundles, publishes or pushes.
# Default: release build/bundle smoke, three suites, the opt-in security soak as its own long step,
# app-model probes, binary/source-control/audit gates.
# --skip-soak: the same without the soak (about half an hour); always ends BLOCKED, for quick iteration only.
# --preflight: read-only hygiene/audit checks only (not release evidence).
# --self-test: exercise the gate's parsers and classifiers using synthetic data only.
# --jail-self-test: execute only the kernel boundary canaries, never product tests.
set -euo pipefail
ROOT=${0:A:h:h}
exec python3 - "$ROOT" "$@" <<'PY'
import os
import hashlib
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(sys.argv[1])
MODE = sys.argv[2:]
# --skip-soak: everything except the long soak. It can never end green: the soak is part of the gate.
SKIP_SOAK = MODE == ["--skip-soak"]
if SKIP_SOAK:
    MODE = []
if MODE not in ([], ["--preflight"], ["--self-test"], ["--jail-self-test"]):
    sys.exit("usage: scripts/check.sh [--skip-soak|--preflight|--self-test|--jail-self-test]")
if MODE == ["--jail-self-test"]:
    os.execv(sys.executable, [sys.executable, str(ROOT / "Tests/SquaredAwayCoreSafetyTests/write_jail.py"), "--self-test"])

# Debug-only switches that must never be in the release binary. Each must still exist in Sources/
# (checked below), so renaming a switch cannot leave this tripwire looking for a string that is gone.
DEBUG_MARKERS = ("SQUAREDAWAY_DEMO", "SQUAREDAWAY_MOCK", "SQUAREDAWAY_SUPPORT_DIR", "SQUAREDAWAY_SNAPSHOT_DIR")
# Besides that list, every environment name the sources read (a subscript with an ALL_CAPS literal)
# is treated as a switch too. The release app reads no environment at all, so a new debug switch is
# covered without anyone remembering to list it (the snapshot switch was once missing from the list).
ENV_NAME = re.compile(r'\[\s*"([A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+)"\s*\]')

def env_switches(source_text):
    return sorted(set(ENV_NAME.findall(source_text)))
NETWORK_TOKENS = ("URLSession", "NSURLSession", "NSURLConnection", "URLRequest", "NSURLRequest",
                  "NWConnection", "NWListener", "NWBrowser", "CFNetwork", "CFSocket", "CFStreamCreatePairWithSocketToHost",
                  "Sparkle", "MetricKit", "MXMetricManager")
NETWORK_C_SYMBOLS = re.compile(r"(?:^|\s)_(?:socket|connect|connectx|getaddrinfo|gethostbyname|sendto|recvfrom|nw_connection_[A-Za-z_]+|nw_listener_[A-Za-z_]+)(?:\s|$)", re.M)
FINDING_ID = re.compile(r"\b(?:AS|SEC|C)-\d+\b", re.I)
CLOSED = re.compile(r"^(?:fixed|closed|resolved|verified)(?:\b|[\s:—-])", re.I)

def open_severe_findings(text):
    """Conservative: a High/Critical finding without explicit status is open.
    Heading bodies end at any next heading. A local Status field controls that finding only;
    historical prose saying 'fixed' or another finding's status cannot close it.
    Severity/status tables are also supported, and inconsistent evidence fails closed.
    """
    findings = []
    headings = list(re.finditer(r"^#{1,6}\s+(.+)$", text, re.M))
    for i, heading in enumerate(headings):
        title = heading.group(1)
        body = text[heading.end():headings[i+1].start() if i+1 < len(headings) else len(text)]
        plain = re.sub(r"[*`]", "", title + "\n" + body)
        identity = FINDING_ID.search(title)
        severity = re.search(r"\b(?:Critical|High)\b", title, re.I)
        if severity is None:
            severity = re.search(r"^\s*(?:[-+]\s*)?Severity\s*:\s*(Critical|High)\b", plain, re.I | re.M)
        if severity is None:
            continue
        status = re.search(r"^\s*(?:[-+]\s*)?Status\s*:\s*(.+)$", plain, re.I | re.M)
        if status:
            closed = bool(CLOSED.match(status.group(1).strip()))
        else:
            # A status written in the heading itself, e.g. "... — High (FIXED 2377c23, retested)", closes that
            # finding only, and only when nothing in it says otherwise. A Status field, when present, wins.
            in_title = re.search(r"\(([^()]*)\)\s*$", re.sub(r"[*`]", "", title))
            words = in_title.group(1).strip() if in_title else ""
            closed = bool(CLOSED.match(words)) and not re.search(r"\b(?:not|un\w+|open|reopen\w*|partly|partial\w*)\b", words, re.I)
        if not closed:
            findings.append(identity.group(0) if identity else title.strip())
    table_headers = None
    for raw in text.splitlines():
        if not raw.lstrip().startswith("|"):
            table_headers = None
            continue
        cells = [re.sub(r"[*`]", "", c).strip() for c in raw.strip().strip("|").split("|")]
        lower = ["severity" if c.lower() == "sev" else c.lower() for c in cells]
        if "severity" in lower and "status" in lower:
            table_headers = lower
            continue
        if table_headers and len(cells) == len(table_headers):
            severity = cells[table_headers.index("severity")]
            status = cells[table_headers.index("status")]
            if re.search(r"\b(high|critical)\b", severity, re.I) and not CLOSED.match(status):
                findings.append(cells[0])
    return sorted(set(findings))

def forbidden_tracked(path):
    parts = Path(path).parts
    generated = {".build", ".swiftpm", "DerivedData", ".swarm", ".claude-flow", ".claude", "node_modules", "__pycache__"}
    if any(p in generated or p.endswith(".app") for p in parts):
        return True
    name = parts[-1] if parts else ""
    return (name == ".DS_Store" or name in {".env", ".env.local", "id_rsa", "id_ed25519"}
            or name.endswith((".dmg", ".zip", ".ipa", ".p12", ".pfx", ".pyc", ".sqlite-wal", ".sqlite-shm")))

def binary_hits(strings, symbols, switches=()):
    hits = [m for m in sorted(set(DEBUG_MARKERS) | set(switches)) if m in strings]
    hits += [m for m in NETWORK_TOKENS if m in strings or m in symbols]
    hits += [m.group(0).strip() for m in NETWORK_C_SYMBOLS.finditer(symbols)]
    return sorted(set(hits))

def unexpected_skips(xml):
    root = ET.fromstring(xml)
    cases = list(root.iter("testcase"))
    if not cases:
        raise ValueError("test report contains no test cases")
    skipped = []
    for case in cases:
        if case.find("skipped") is None:
            continue
        label = case.get("classname", "") + "/" + case.get("name", "")
        # Child probes run via parents. The opt-in manual tree generator and the opt-in timing probe
        # (PerfProbeTests: "not a pass/fail gate", it prints listing times) are not assertion suites.
        # All skipped correctness/soak/cross-volume tests still block the gate.
        if any(child in label for child in ("ChildEntryPoints", "crashChildProbe", "regexChildProbe", "TortureTreeGenerator", "PerfProbeTests")):
            continue
        skipped.append(label)
    return skipped

def self_test():
    assert open_severe_findings("### AS-001 — High: bug\n**Status:** OPEN\n") == ["AS-001"]
    assert open_severe_findings("### AS-001 — High: old\n**Status:** FIXED — test passed\n") == []
    assert open_severe_findings("## SEC-9: problem\n**Severity:** Critical\n") == ["SEC-9"]
    assert open_severe_findings("### AS-1 High\nMentioned fixed elsewhere.\n### AS-2 High\nStatus: fixed\n") == ["AS-1"]
    assert open_severe_findings("| ID | Severity | Status |\n|---|---|---|\n| SEC-1 | High | OPEN |\n") == ["SEC-1"]
    assert open_severe_findings("| ID | Sev | Status |\n|---|---|---|\n| SEC-1 | High | OPEN |\n") == ["SEC-1"]
    assert open_severe_findings("### AS-1 High\nStatus: not fixed\n") == ["AS-1"]
    assert open_severe_findings("### AS-1 High\nStatus: accepted\n") == ["AS-1"]
    assert open_severe_findings("### SEC-044 Root escape — High (FIXED 2377c23, retested)\nDetails.\n") == []
    assert open_severe_findings("### SEC-1 Escape — High (fixed abc, not verified)\n") == ["SEC-1"]
    assert open_severe_findings("### SEC-1 Escape — High (fixed abc, unverified)\n") == ["SEC-1"]
    assert open_severe_findings("### SEC-1 Escape — High (FIXED abc)\nStatus: open\n") == ["SEC-1"]
    assert open_severe_findings("### SEC-2 Escape — High (open)\n") == ["SEC-2"]
    assert open_severe_findings("### SEC-3 Escape (see note) — High\nfixed elsewhere\n") == ["SEC-3"]
    assert forbidden_tracked(".swarm/state.db") and forbidden_tracked("out/SquaredAway.app/Contents/MacOS/SquaredAwayFiles")
    assert not forbidden_tracked("Sources/SquaredAwayCore/API.swift")
    assert binary_hits("SQUAREDAWAY_DEMO", "                 U _socket\n") == ["SQUAREDAWAY_DEMO", "_socket"]
    assert binary_hits("harmless text", " U _malloc\n") == []
    assert env_switches('let d = env["SQUAREDAWAY_NEW_SWITCH"]; let x = table["key"]; e["HOME"]') == ["SQUAREDAWAY_NEW_SWITCH"]
    assert binary_hits("has SQUAREDAWAY_NEW_SWITCH inside", "", ["SQUAREDAWAY_NEW_SWITCH"]) == ["SQUAREDAWAY_NEW_SWITCH"]
    assert binary_hits("clean", "", ["SQUAREDAWAY_NEW_SWITCH"]) == []
    assert unexpected_skips('<testsuite><testcase name="real"><skipped/></testcase></testsuite>') == ["/real"]
    assert unexpected_skips('<testsuite><testcase name="crashChildProbe"><skipped/></testcase></testsuite>') == []
    assert unexpected_skips('<testsuite><testcase classname="SquaredAwaySecurityTests.TortureTreeGenerator" name="makeTortureTree"><skipped/></testcase></testsuite>') == []
    try:
        unexpected_skips('<testsuite/>')
    except ValueError:
        pass
    else:
        raise AssertionError("empty test report was accepted")
    print("PASS check.sh self-test (synthetic audit, tracked-file, binary and skipped-test cases)")

if MODE == ["--self-test"]:
    self_test()
    sys.exit(0)

failures = []
def fail(message):
    failures.append(message)
    print("FAIL " + message, flush=True)

def read_command(args):
    return subprocess.check_output(args, cwd=ROOT, text=True, stderr=subprocess.STDOUT)

def preflight():
    try:
        tracked = read_command(["git", "ls-files", "-z"]).split("\0")
        ignored = read_command(["git", "ls-files", "-ci", "--exclude-standard", "-z"]).split("\0")
        bad = sorted({p for p in tracked if p and forbidden_tracked(p)} | {p for p in ignored if p})
        if bad:
            fail("tracked generated/private files: " + ", ".join(bad))
        else:
            print("PASS tracked-file hygiene", flush=True)
    except (OSError, subprocess.CalledProcessError) as error:
        fail("cannot establish tracked-file hygiene: " + str(error))
    for path in [ROOT / "docs/SAFETY_AUDIT.md", ROOT / "docs/SECURITY_REVIEW.md"]:
        try:
            findings = open_severe_findings(path.read_text())
            if findings:
                fail(path.name + " open/unverified High or Critical: " + ", ".join(findings))
            else:
                print("PASS " + path.name + " severe-finding gate", flush=True)
        except OSError as error:
            fail("missing/unreadable required review " + str(path) + ": " + str(error))

preflight()
if MODE == ["--preflight"]:
    print("Preflight only; no build or tests executed. This is not release evidence.")
    sys.exit(1 if failures else 0)

LOGS = ROOT / ".build/local/check"
LOGS.mkdir(parents=True, exist_ok=True)

def source_fingerprint():
    digest = hashlib.sha256()
    for folder in ("Sources", "Tests", "scripts"):
        for path in sorted((ROOT / folder).rglob("*")):
            if path.is_file() and path.suffix in {".swift", ".sh", ".py"}:
                digest.update(str(path.relative_to(ROOT)).encode())
                digest.update(path.read_bytes())
    digest.update((ROOT / "Package.swift").read_bytes())
    return digest.hexdigest()

baseline = source_fingerprint()
def run(label, command, timeout, extra_env=None):
    logfile = LOGS / (label + ".log")
    print("RUN " + label + " -> " + str(logfile), flush=True)
    try:
        with logfile.open("w") as output:
            process = subprocess.Popen(command, cwd=ROOT, stdout=output, stderr=subprocess.STDOUT, start_new_session=True,
                                       env=dict(os.environ, **extra_env) if extra_env else None)
            try:
                result = process.wait(timeout=timeout)
            except (subprocess.TimeoutExpired, KeyboardInterrupt):
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
                fail(label + " timed out or interrupted; owned process group stopped")
                return False
        if result:
            fail(label + " exited " + str(result))
            print("\n".join(logfile.read_text(errors="replace").splitlines()[-18:]), flush=True)
            return False
        print("PASS " + label, flush=True)
        return True
    except OSError as error:
        fail(label + ": " + str(error))
        return False

# Always run the build and every suite even when an audit gate is already red, to give useful evidence.
# Release build failures never fall back to a previously built binary.
built = run("release-build", ["/bin/zsh", str(ROOT / "scripts/build.sh")], 300)
if built:
    executable = ROOT / ".build/local/SquaredAwayFiles"
    if not executable.is_file():
        fail("release executable missing: " + str(executable))
    else:
        source_text = "\n".join(p.read_text(errors="replace") for p in (ROOT / "Sources").rglob("*.swift"))
        stale = [m for m in DEBUG_MARKERS if m not in source_text]
        if stale:
            fail("debug-switch tripwire is stale: not found anywhere in Sources/: " + ", ".join(stale)
                 + " (a switch was renamed; update DEBUG_MARKERS in scripts/check.sh)")
        try:
            hits = binary_hits(read_command(["/usr/bin/strings", "-a", str(executable)]),
                               read_command(["/usr/bin/nm", "-u", str(executable)]), env_switches(source_text))
            if hits:
                fail("release binary contains debug/network surface: " + ", ".join(hits))
            else:
                print("PASS release binary debug/network tripwires", flush=True)
        except (OSError, subprocess.CalledProcessError) as error:
            fail("release binary inspection failed: " + str(error))

# The smoke flow exercises the live engine too: it must obey the same write-jail rule.
# Do not run an older, unjailed smoke script while its owner is integrating the hook.
smoke = ROOT / "scripts/smoke.sh"
if built:
    if not smoke.is_file():
        fail("required release smoke runner is missing")
    elif "write_jail.py" not in smoke.read_text():
        fail("release smoke runner has no write-jail hook; refusing unjailed engine execution")
    elif run("release-bundle", ["/bin/zsh", str(ROOT / "scripts/bundle.sh")], 120):
        run("release-smoke", ["/bin/zsh", str(smoke), "--no-build"], 180)

CLT = Path("/Library/Developer/CommandLineTools")
FRAMEWORKS = CLT / "Library/Developer/Frameworks"
TEST_BUILD = ROOT / ".build/local/check-tests"
TEST_BUILD.mkdir(parents=True, exist_ok=True)
runner = TEST_BUILD / "Runner.swift"
runner.write_text("import Testing\n@main struct CheckTestRunner { static func main() async { await Testing.__swiftPMEntryPoint() as Never } }\n")
core_sources = sorted(str(p) for p in (ROOT / "Sources/SquaredAwayCore").rglob("*.swift"))
core_ready = run("test-core-compile", ["/usr/bin/swiftc", "-swift-version", "5", "-parse-as-library",
    "-target", "arm64-apple-macosx14.0", "-Onone", "-g", "-enable-testing", "-module-name", "SquaredAwayCore",
    "-emit-module", "-emit-module-path", str(TEST_BUILD / "SquaredAwayCore.swiftmodule"), "-emit-library", "-static",
    *core_sources, "-o", str(TEST_BUILD / "libSquaredAwayCore.a")], 300)
jail = ROOT / "Tests/SquaredAwayCoreSafetyTests/write_jail.py"
jail_ready = run("write-jail-canaries", [sys.executable, str(jail), "--self-test"], 30)

soak_binary = None
for suite in ("SquaredAwayCoreTests", "SquaredAwayCoreSafetyTests", "SquaredAwaySecurityTests"):
    report = LOGS / (suite + ".xml")
    # A unique file prevents a stale report from satisfying this invocation.
    with tempfile.NamedTemporaryFile(dir=LOGS, prefix=suite + "-", suffix=".xml", delete=False) as temporary:
        current = Path(temporary.name)
    sources = sorted(str(p) for p in (ROOT / "Tests" / suite).rglob("*.swift"))
    if not sources:
        fail(suite + " contains no test sources")
        continue
    binary = TEST_BUILD / suite
    compiled = core_ready and run(suite + "-compile", ["/usr/bin/swiftc", "-swift-version", "5", "-parse-as-library",
        "-target", "arm64-apple-macosx14.0", "-Onone", "-g", "-module-name", suite,
        "-plugin-path", str(CLT / "usr/lib/swift/host/plugins/testing"), "-I", str(TEST_BUILD), "-L", str(TEST_BUILD),
        "-lSquaredAwayCore", "-F", str(FRAMEWORKS), "-framework", "Testing", "-Xlinker", "-rpath", "-Xlinker", str(FRAMEWORKS),
        "-Xlinker", "-rpath", "-Xlinker", str(CLT / "Library/Developer/usr/lib"), *sources, str(runner), "-o", str(binary)], 300)
    if not (compiled and jail_ready):
        fail(suite + " not executed: compile or write-jail unavailable (no unjailed fallback)")
        continue
    ok = run(suite, [sys.executable, str(jail), "--", str(binary), "--xunit-output", str(current)], 900)
    try:
        skips = unexpected_skips(current.read_text())
        # The soak is opt-in (SQUAREDAWAY_SEC_SOAK=1) and far longer than this step's limit: it gets its own
        # step below. Its skip here is excused ONLY by that step executing and passing.
        if any("SoakTests" in s for s in skips):
            soak_binary = binary
            skips = [s for s in skips if "SoakTests" not in s]
        if skips:
            fail(suite + " has unexecuted tests (including gated/optional coverage): " + ", ".join(skips[:12])
                 + (" ..." if len(skips) > 12 else ""))
        current.replace(report)
    except (OSError, ET.ParseError, ValueError) as error:
        fail(suite + " lacks a valid current test report: " + str(error))

if soak_binary is not None:
    if SKIP_SOAK:
        fail("SquaredAwaySecurityTests soak not executed (--skip-soak); the release gate needs it")
    else:
        soak_report = LOGS / "SquaredAwaySecurityTests-soak.xml"
        soak_report.unlink(missing_ok=True)
        # Mythos's defaults (100,000 files, 3 cycles), inside the same write jail. One hour limit.
        run("SquaredAwaySecurityTests-soak", [sys.executable, str(jail), "--", str(soak_binary), "--filter", "SoakTests",
            "--xunit-output", str(soak_report)], 3600,
            # Pinned: a caller's environment must not be able to shrink the soak the gate relies on.
            extra_env={"SQUAREDAWAY_SEC_SOAK": "1", "SQUAREDAWAY_SEC_SOAK_FILES": "100000", "SQUAREDAWAY_SEC_SOAK_CYCLES": "3"})
        try:
            executed = [c for c in ET.fromstring(soak_report.read_text()).iter("testcase") if c.find("skipped") is None]
            if not executed:
                fail("SquaredAwaySecurityTests soak did not execute (still skipped or filtered out)")
        except (OSError, ET.ParseError) as error:
            fail("SquaredAwaySecurityTests soak lacks a valid test report: " + str(error))

run("app-model", ["/bin/zsh", str(ROOT / "Tests/SquaredAwayCoreSafetyTests/run_app_model.sh")], 120)
# Other panes may land a finding while the tests run: recheck the live reviews at the end.
preflight()
if source_fingerprint() != baseline:
    fail("sources/tests/scripts changed during verification; this mixed run cannot clear the release gate")
if failures:
    print("\nBLOCKED: " + str(len(failures)) + " check(s) failed. Logs: " + str(LOGS))
    sys.exit(1)
print("\nPASS local verification. This is NOT permission to distribute; owner sign-off remains mandatory.")
PY
