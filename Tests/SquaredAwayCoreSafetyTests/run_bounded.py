#!/usr/bin/env python3
"""Bound the entire suite, including a broken scanner's noncooperative traversal.

Run with: python3 /absolute/path/to/Tests/SquaredAwayCoreSafetyTests/run_bounded.py
Extra arguments are forwarded to Swift Testing, e.g. --filter MutationSafetyTests.
"""
import os
from pathlib import Path
import signal
import subprocess
import sys

repo = Path(__file__).resolve().parents[2]
if "write_jail.py" not in (repo / "scripts/test.sh").read_text():
    sys.exit("Refusing unjailed tests: use scripts/check.sh until the test.sh write-jail hook lands.")
command = [str(repo / "scripts/test.sh"), str(repo / "Tests/SquaredAwayCoreSafetyTests")]
if len(sys.argv) > 1:
    command += ["--", *sys.argv[1:]]
process = subprocess.Popen(command, cwd=repo, start_new_session=True)
try:
    result = process.wait(timeout=180)
except (subprocess.TimeoutExpired, KeyboardInterrupt):
    # Terminate only this runner's process group; hung regex child/scanner cannot linger.
    os.killpg(process.pid, signal.SIGKILL)
    process.wait()
    print("Safety runner exceeded 180 seconds or was interrupted; test group killed.", file=sys.stderr)
    result = 124
sys.exit(result)
