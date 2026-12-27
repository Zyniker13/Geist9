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

import codecs
import os
import re
import signal
import subprocess
import sys
import threading
import time

XCTEST_START = re.compile(r"Test Case '(.+?)' started")
XCTEST_END = re.compile(r"Test Case '(.+?)' (?:passed|failed|skipped)")
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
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
    # Give the command a pseudo-terminal when there is one, so test runners
    # write each line as it happens: through a pipe, macOS XCTest holds all
    # of its output until the run ends, and a hang would show nothing.
    try:
        import pty
        master, slave = pty.openpty()
    except (ImportError, OSError):
        master, slave = None, None
    if master is not None:
        proc = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=slave,
                                stderr=slave, start_new_session=True)
        os.close(slave)
    else:
        proc = subprocess.Popen(command, stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                start_new_session=True)
    running = {}
    seen = []

    def on_signal(signum, _frame):
        stop_group(proc)
        sys.exit(128 + signum)

    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(sig, on_signal)

    def chunks():
        if master is None:
            while True:
                data = proc.stdout.read1(65536)
                if not data:
                    return
                yield data
        while True:
            try:
                data = os.read(master, 65536)
            except OSError:  # Linux reports EIO once every writer has closed
                return
            if not data:
                return
            yield data

    def track(line):
        plain = ANSI.sub("", line)
        for start, end in ((XCTEST_START, XCTEST_END),
                           (SWIFT_TESTING_START, SWIFT_TESTING_END)):
            m = start.search(plain)
            if m:
                running[m.group(1)] = time.monotonic()
                seen.append(True)
            m = end.search(plain)
            if m:
                running.pop(m.group(1), None)

    def pump():
        pending = ""
        decoder = codecs.getincrementaldecoder("utf-8")("replace")
        for data in chunks():
            text = decoder.decode(data).replace("\r\n", "\n")
            sys.stdout.write(text)
            sys.stdout.flush()
            pending += text
            *lines, pending = pending.split("\n")
            for line in lines:
                track(line)
        tail = decoder.decode(b"", True)
        if tail:
            sys.stdout.write(tail)
            sys.stdout.flush()
            pending += tail
        if pending:
            track(pending)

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
        if not seen:
            print("run-bounded: no test had started (the hang is in the build, "
                  "or the runner printed no progress)", file=sys.stderr)
        elif not running:
            print("run-bounded: every test that started had finished "
                  "(the hang is between tests or after them)", file=sys.stderr)
        return 124
    stop_group(proc)
    reader.join(timeout=5)
    if master is not None:
        os.close(master)
    return status


if __name__ == "__main__":
    sys.exit(main())
