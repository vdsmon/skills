#!/usr/bin/env python3
"""Run a job in a process of its own, so that nothing that ends its caller or its watch ends the job.

  crew job start <command> [<argument>...]  print the job's folder; for a compound command: sh -c '<a> && <b>'
  crew job wait <folder>                    print the job's exit status and end with it, or say that it was killed without one

The folder holds the job's pid, its log and, once it ends, its status.
"""

import os
import subprocess
import sys
import time
from pathlib import Path
from tempfile import mkdtemp


def start(command):
    folder = Path(mkdtemp(prefix="crew-job-"))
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


def wait(folder):
    pid, status = int((folder / "pid").read_text()), folder / "status"
    # The status ends the wait too: by then the system may have given the pid to another process.
    while running(pid) and not (status.exists() and status.stat().st_size):
        time.sleep(1)
    if not status.exists():
        print(f"crew job: killed without an exit status. Log: {folder}/log", file=sys.stderr)
        return 1
    code = int(status.read_text())
    print(f"crew job: ended with exit status {code}")  # Tells the job's own 124 or 137 from those of a timeout around this watch.
    return code


def main(args):
    if args[:1] == ["start"] and len(args) > 1:
        return start(args[1:])
    if args[:1] == ["wait"] and len(args) == 2:
        return wait(Path(args[1]))
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
