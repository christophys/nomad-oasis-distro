"""The Jupyter Server extension (queue / JupyterLab forwarding) and the desktop helper, with a stand-in program."""
import json
import os
import pathlib
import subprocess
import sys
import time

import pytest

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE.parent / "nomad_open_handler"))


@pytest.fixture()
def home(tmp_path, monkeypatch):
    monkeypatch.setenv("HOME", str(tmp_path))
    up = tmp_path / "uploads" / "U1"
    up.mkdir(parents=True)
    for n in ("a.tif", "b.cif", "c.tif", "nb.ipynb"):
        (up / n).write_text("x")
    return tmp_path


def test_handler_functions(home):
    pytest.importorskip("jupyter_server")
    import nomad_open_handler as h
    assert h.resolve("uploads/U1/a.tif") == (home / "uploads/U1/a.tif").resolve()
    assert h.resolve("uploads/../../etc/passwd") is None
    req = h.queue(home / "uploads/U1/a.tif")
    assert json.loads(req.read_text())["path"] == str(home / "uploads/U1/a.tif")
    assert ".ipynb" in h.lab_suffixes()


def test_desktop_helper(home, tmp_path):
    q = home / ".cache" / "nomad-open"
    q.mkdir(parents=True)
    log = tmp_path / "calls.txt"
    prog = tmp_path / "prog.sh"
    prog.write_text(f'#!/bin/sh\necho "$@" >> {log}\nsleep 30\n')
    prog.chmod(0o755)
    up = home / "uploads" / "U1"
    for i, n in enumerate(("a.tif", "b.cif")):                       # requested before the desktop starts
        (q / f"{i:03d}.json").write_text(json.dumps({"path": str(up / n)}))
    (q / "009.json").write_text(json.dumps({"path": str(up / "missing.tif")}))
    env = dict(os.environ, HOME=str(home))
    p = subprocess.Popen([sys.executable, str(HERE.parent / "nomad_open_desktop.py"), "--delay", "0.5", "--",
                          str(prog), "-x"], env=env)
    try:
        time.sleep(2.0)
        (q / "100.json").write_text(json.dumps({"path": str(up / "c.tif")}))   # while the program runs
        time.sleep(2.0)
    finally:
        p.terminate()
        p.wait(10)
    calls = log.read_text().splitlines()
    assert calls == [f"-x {up / 'a.tif'} {up / 'b.cif'}", f"-x {up / 'c.tif'}"]
    assert not list(q.glob("*.json"))


def test_desktop_helper_starts_without_requests(home, tmp_path):
    log = tmp_path / "calls.txt"
    prog = tmp_path / "prog.sh"
    prog.write_text(f'#!/bin/sh\necho "start $@" >> {log}\n')
    prog.chmod(0o755)
    env = dict(os.environ, HOME=str(home))
    subprocess.run([sys.executable, str(HERE.parent / "nomad_open_desktop.py"), "--delay", "0", "--once", "--",
                    str(prog)], env=env, check=True, timeout=20)
    time.sleep(0.5)
    assert log.read_text().splitlines() == ["start "]
