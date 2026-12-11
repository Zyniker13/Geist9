#!/usr/bin/env python3
"""Run a command with a time limit, and leave nothing behind.

Usage: scripts/run-bounded.py SECONDS COMMAND [ARG...]

The command runs in its own process group. When it exits, when the time
limit passes, or when this script is stopped, the whole group is stopped
(TERM, then KILL after 5 seconds), so no test helper outlives the run.

Before it starts, it stops test processes left over from an earlier run of
this package: a `PackageTests` binary under this package's `.build` folder,
or a test runner (`xctest`, `swiftpm-testing-helper`, or
`swiftpm-xctest-helper`) given such a bundle. Nothing else is touched, even a
command that only mentions that path.

On a timeout it prints the tests that had started but not finished, and
exits with status 124. Otherwise it exits with the command's status.
"""

import os
import re
import signal
import subprocess
import sys
import threading
import time

XCTEST_START = re.compile(r"Test Case '(.+?)' started")
XCTEST_END = re.compile(r"Test Case '(.+?)' (?:passed|failed|skipped)")
SWIFT_TESTING_START = re.compile(r"^\S+ Test (.+?) started\.\s*$")
SWIFT_TESTING_END = re.compile(r"^\S+ Test (.+?) (?:passed|failed|skipped)\b")


def stop_group(proc):
    """TERM the command's process group, then KILL it if still there after 5 s."""
    pgid = proc.pid
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(pgid, sig)
        except (ProcessLookupError, PermissionError):
            return
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            proc.poll()  # reap the group leader, so a zombie doesn't count
            try:
                os.killpg(pgid, 0)
            except (ProcessLookupError, PermissionError):
                return
            time.sleep(0.1)


RUNNERS = {"xctest", "swiftpm-testing-helper", "swiftpm-xctest-helper"}


def is_test_bundle(path, build):
    return path.startswith(build) and "PackageTests" in path


def is_leftover_test(argv, build):
    """True for this package's test binary, or a test runner running it."""
    if not argv:
        return False
    if is_test_bundle(argv[0], build):
        return True
    if os.path.basename(argv[0]) in RUNNERS:
        return any(is_test_bundle(arg, build) for arg in argv[1:])
    return False


def stop_leftovers():
    """Stop test processes left over from an earlier run of this package."""
    build = os.path.join(os.getcwd(), ".build") + os.sep
    try:
        out = subprocess.run(["ps", "-eo", "pid=,command="], capture_output=True,
                             text=True, check=False).stdout
    except OSError:
        return
    me = os.getpid()
    for line in out.splitlines():
        parts = line.strip().split(None, 1)
        if len(parts) != 2 or not parts[0].isdigit():
            continue
        pid, command = int(parts[0]), parts[1]
        if pid == me or not is_leftover_test(command.split(), build):
            continue
        print(f"run-bounded: stopping leftover test process {pid}: {command[:120]}",
              file=sys.stderr)
        for sig in (signal.SIGTERM, signal.SIGKILL):
            try:
                os.kill(pid, sig)
            except (ProcessLookupError, PermissionError):
                break
            time.sleep(2)


def main():
    if len(sys.argv) < 3 or not sys.argv[1].isdigit():
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    limit = int(sys.argv[1])
    command = sys.argv[2:]

    stop_leftovers()
    proc = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            start_new_session=True)
    running = {}

    def on_signal(signum, _frame):
        stop_group(proc)
        sys.exit(128 + signum)

    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, on_signal)

    def pump():
        for raw in proc.stdout:
            line = raw.decode("utf-8", "replace")
            sys.stdout.write(line)
            sys.stdout.flush()
            for start, end in ((XCTEST_START, XCTEST_END),
                               (SWIFT_TESTING_START, SWIFT_TESTING_END)):
                m = start.search(line)
                if m:
                    running[m.group(1)] = time.monotonic()
                m = end.search(line)
                if m:
                    running.pop(m.group(1), None)

    reader = threading.Thread(target=pump, daemon=True)
    reader.start()
    try:
        status = proc.wait(timeout=limit)
    except subprocess.TimeoutExpired:
        now = time.monotonic()
        stop_group(proc)
        proc.wait()
        reader.join(timeout=5)
        print(f"\nrun-bounded: timed out after {limit} s: {' '.join(command)}",
              file=sys.stderr)
        for name, started in sorted(running.items(), key=lambda kv: kv[1]):
            print(f"run-bounded: still running after {now - started:.0f} s: {name}",
                  file=sys.stderr)
        if not running:
            print("run-bounded: no test had started and not finished "
                  "(the hang is in the build or between tests)", file=sys.stderr)
        return 124
    stop_group(proc)
    reader.join(timeout=5)
    return status


if __name__ == "__main__":
    sys.exit(main())
