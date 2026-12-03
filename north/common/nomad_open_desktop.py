#!/usr/bin/env python3
"""Desktop helper of the NOMAD tools Fiji and VESTA (NORTH): opens the files NOMAD asks for.

Started by the autostart of the desktop session in place of the program's own autostart entry:

    nomad_open_desktop.py [--delay S] -- PROGRAM [ARGS...]

* at the start, it waits ``--delay`` seconds (default 2) for requests and starts the program once, with the
  files already requested (the request comes before the desktop is shown);
* afterwards, each request starts ``PROGRAM [ARGS...] FILES``: Fiji passes the files to its running window,
  VESTA opens them in another window; if the user closed the program, this starts it again.

Requests are written by the Jupyter Server extension ``nomad_open_handler`` (``/open/<path>``) as small JSON files
into ``NOMAD_OPEN_QUEUE`` (default ``~/.cache/nomad-open``).
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import subprocess
import sys
import time

POLL_S = 0.5


def queue_dir() -> pathlib.Path:
    return pathlib.Path(os.environ.get("NOMAD_OPEN_QUEUE", "~/.cache/nomad-open")).expanduser()


def take_files(q: pathlib.Path) -> list[str]:
    """Paths of the queued requests (removed from the queue), oldest first."""
    files = []
    for req in sorted(q.glob("*.json")):
        try:
            path = json.loads(req.read_text())["path"]
        except (OSError, ValueError, KeyError):
            path = None
        try:
            req.unlink()
        except OSError:
            continue                      # taken by another reader
        if path and os.path.exists(path):
            files.append(path)
    return files


def launch(command: list[str], files: list[str]) -> subprocess.Popen:
    print(f"nomad-open: {' '.join(command)} {' '.join(files)}", flush=True)
    return subprocess.Popen([*command, *files], cwd=os.path.expanduser("~"), start_new_session=True)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--delay", type=float, default=2.0, help="seconds to wait for requests before the first start")
    ap.add_argument("--once", action="store_true", help="handle the start and stop (for tests)")
    ap.add_argument("command", nargs=argparse.REMAINDER, help="program and its arguments (after --)")
    a = ap.parse_args(argv)
    command = a.command[1:] if a.command[:1] == ["--"] else a.command
    if not command:
        ap.error("no program given")
    q = queue_dir()
    q.mkdir(parents=True, exist_ok=True)
    time.sleep(a.delay)
    procs = [launch(command, take_files(q))]
    if a.once:
        return 0
    while True:
        time.sleep(POLL_S)
        files = take_files(q)
        if files:
            procs.append(launch(command, files))
        procs = [p for p in procs if p.poll() is None]      # reap finished launchers


if __name__ == "__main__":
    sys.exit(main())
