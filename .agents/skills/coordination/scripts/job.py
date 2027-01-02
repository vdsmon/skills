#!/usr/bin/env python3
"""Run a job in a process of its own, so that nothing that ends its caller or its watch ends the job.

  job.py start <command> [<argument>...]  print the job's folder; for a compound command: sh -c '<a> && <b>'
  job.py wait <folder> [--stall <minutes>]
                                          print the job's exit status and end with it, or say that it was killed without
                                          one; with --stall, end with 75 once the log has not grown for that long, and
                                          leave the job running

The folder holds the job's pid, its log and, once it ends, its status. It stays until someone deletes it.
"""

import argparse
import os
import subprocess
import sys
import time
from pathlib import Path
from tempfile import mkdtemp

STALLED = 75
JOBS = Path.home() / ".agents/state/jobs"


def start(command):
    JOBS.mkdir(parents=True, exist_ok=True)
    folder = Path(mkdtemp(prefix="job-", dir=JOBS))
    with (folder / "log").open("w") as log:
        job = subprocess.Popen(["sh", "-c", '"$@"; echo $? >"$0/status"', folder, *command],
                               stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True)
    (folder / "pid").write_text(f"{job.pid}\n")
    print(folder)
    return 0


def running(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:  # A sandbox may hide a live process behind this.
        pass
    return True


def wait(folder, stall):
    pid, status, log = int((folder / "pid").read_text()), folder / "status", folder / "log"
    # The status ends the wait too: by then the system may have given the pid to another process.
    while running(pid) and not (status.exists() and status.stat().st_size):
        # Read from the file, so that a watch that restarts does not count from zero.
        if stall is not None and (quiet := (time.time() - log.stat().st_mtime) / 60) >= stall:
            print(f"job.py: stalled: still running, but its log has not grown for {quiet:.0f} minutes. Log: {log}", file=sys.stderr)
            return STALLED
        time.sleep(1)
    if not status.exists():
        print(f"job.py: killed without an exit status. Log: {log}", file=sys.stderr)
        return 1
    code = int(status.read_text())
    print(f"job.py: ended with exit status {code}")  # Tells the job's own 124 or 137 from those of a timeout around this watch.
    return code


def main(args):
    if args[:1] == ["start"] and len(args) > 1:
        return start(args[1:])
    if args[:1] == ["wait"]:
        parser = argparse.ArgumentParser(prog="job.py wait", allow_abbrev=False)
        parser.add_argument("folder", type=Path)
        parser.add_argument("--stall", type=float, metavar="MINUTES")
        return wait(**vars(parser.parse_args(args[1:])))
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
