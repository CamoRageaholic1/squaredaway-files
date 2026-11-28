#!/usr/bin/env python3
"""Run a test executable in a macOS write jail. No fallback to unjailed execution.

Usage: python3 /absolute/path/write_jail.py -- <test binary> [arguments]
       python3 /absolute/path/write_jail.py --self-test
Only unique test temp roots, the checkout's .build, the real user's .Trash and /dev are writable.
All subprocesses inherit the same kernel sandbox. Profile parameters are absolute canonical paths.
"""
import os
from pathlib import Path
import pwd
import shutil
import signal
import subprocess
import sys
import tempfile

REPO = Path(__file__).resolve().parents[2]
SANDBOX = Path("/usr/bin/sandbox-exec")
PROFILE = """(version 1)
(allow default)
(deny file-write*)
(allow file-write*
    (subpath (param "TEST_ROOT"))
    (subpath (param "BUILD_ROOT"))
    (subpath (param "TRASH_ROOT"))
    (subpath "/dev"))
(deny network*)
"""

# Probe only owned canaries. A failed boundary can damage no real user file.
PROBE = r'''
import errno, os, pathlib, sys
allowed, denied = map(pathlib.Path, sys.argv[1:])
(allowed / "write-ok").write_text("allowed")
victim = denied / "canary"
checks = [
    lambda: victim.write_text("BAD"),
    lambda: os.rename(victim, allowed / "stolen"),
    lambda: (allowed / "escape" / "canary").write_text("BAD"),
]
for check in checks:
    try:
        check()
    except OSError as error:
        if error.errno not in (errno.EPERM, errno.EACCES):
            raise
    else:
        raise RuntimeError("write-jail boundary was not enforced")
assert victim.read_text() == "intact"
print("PASS write-jail canaries: allowed temp write; denied outside write, source rename, symlink escape", flush=True)
'''

def mounted_under(root):
    """Mount points inside `root` (deepest first). Only this invocation's own container is ever asked."""
    try:
        listing = subprocess.run(["/sbin/mount"], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    points = []
    for line in listing.splitlines():
        if " on " in line:
            point = line.split(" on ", 1)[1].rsplit(" (", 1)[0]
            if point.startswith(str(root) + "/"):
                points.append(point)
    return sorted(points, key=len, reverse=True)

def detach_owned_images(root):
    """A test process that was stopped never runs its own detach. Its disk images live under the
    container, so they are detached here before the container is removed. Plain detach first; force
    only for these test-owned images, after the test process is gone."""
    for point in mounted_under(root):
        for extra in ([], ["-force"]):
            try:
                if subprocess.run(["/usr/bin/hdiutil", "detach", "-quiet", *extra, point],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30).returncode == 0:
                    break
            except (OSError, subprocess.SubprocessError):
                pass
    left = mounted_under(root)
    if left:
        print("WRITE-JAIL could not detach test image(s): " + ", ".join(left), file=sys.stderr)

def stop_requested(signum, _frame):
    # Turn a stop request into an ordinary exit, so the cleanup below runs (subprocess.run kills the
    # test process on the way out). A hard kill of this wrapper cannot be handled by anything.
    raise SystemExit(128 + signum)

def main():
    for name in ("SIGTERM", "SIGINT", "SIGHUP"):
        signal.signal(getattr(signal, name), stop_requested)
    args = sys.argv[1:]
    if args == ["--self-test"]:
        command = None
    elif len(args) >= 2 and args[0] == "--":
        command = args[1:]
        executable = Path(command[0])
        if not executable.is_absolute() or not executable.is_file():
            raise ValueError("test executable must be an existing absolute path")
    else:
        raise ValueError("usage: write_jail.py --self-test | -- /absolute/test-binary [args]")
    if not SANDBOX.is_file():
        raise RuntimeError("sandbox-exec unavailable; refusing to execute tests")
    # Do not trust an inherited TMPDIR to select the jail itself.
    container = Path(tempfile.mkdtemp(prefix="SquaredAway-write-jail-", dir="/private/tmp")).resolve()
    allowed = container / "allowed"
    denied = container / "denied"
    allowed.mkdir(mode=0o700); denied.mkdir(mode=0o700)
    (denied / "canary").write_text("intact")
    (allowed / "escape").symlink_to(denied, target_is_directory=True)
    build = (REPO / ".build").resolve()
    trash = (Path(pwd.getpwuid(os.getuid()).pw_dir) / ".Trash").resolve()
    launch = [str(SANDBOX), "-D", "TEST_ROOT=" + str(allowed), "-D", "BUILD_ROOT=" + str(build),
              "-D", "TRASH_ROOT=" + str(trash), "-p", PROFILE]
    environment = os.environ.copy()
    environment.update(SQUAREDAWAY_TEST_TEMP_ROOT=str(allowed), TMPDIR=str(allowed) + "/",
                       TMP=str(allowed), TEMP=str(allowed), PYTHONDONTWRITEBYTECODE="1")
    # Cross-volume fixtures must also remain inside the explicitly allowed write areas.
    second = environment.get("SQUAREDAWAY_SAFETY_SECOND_VOLUME")
    if second:
        path = Path(second).resolve()
        if not (path.is_relative_to(build) or path.is_relative_to(allowed)):
            shutil.rmtree(container)
            raise ValueError("SECOND_VOLUME must be mounted under .build or the test temp root to respect the write-jail")
    try:
        subprocess.run(launch + [sys.executable, "-c", PROBE, str(allowed), str(denied)],
                       env=environment, cwd=REPO, check=True, timeout=15)
        if command is None:
            return 0
        print("WRITE-JAIL temp root: " + str(allowed), flush=True)
        return subprocess.run(launch + command, env=environment, cwd=REPO).returncode
    finally:
        # Only this invocation's own directory. Existing Trash contents are never cleaned here.
        # Deep-tree probes can make even cleanup take minutes. Bound it independently and retain
        # the owned fixture for inspection on failure; never mask this by widening the sandbox.
        detach_owned_images(container)
        try:
            subprocess.run([sys.executable, "-c", "import shutil,sys; shutil.rmtree(sys.argv[1])", str(container)],
                           check=True, timeout=15)
        except subprocess.SubprocessError:
            print("WRITE-JAIL cleanup incomplete; retained owned fixture: " + str(container), file=sys.stderr)
            raise

if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print("WRITE-JAIL FAILED (tests not run unjailed): " + str(error), file=sys.stderr)
        sys.exit(125)
