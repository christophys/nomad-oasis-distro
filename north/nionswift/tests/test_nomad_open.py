"""Nion Swift with the plug-in nomad_open, headless (Qt offscreen), in a fresh home folder.

Needs ``pip install nionswift nionswift-io pyside6 pillow pytest`` (and the Jupyter Server extension:
``pip install ./north/nionswift/nomad_open_handler``). Run: ``pytest north/nionswift/tests``.
"""
import io
import json
import os
import pathlib
import shutil
import subprocess
import sys
import textwrap
import zipfile

import numpy as np
import pytest

pytest.importorskip("nionswift")
pytest.importorskip("PySide6")

HERE = pathlib.Path(__file__).resolve().parent
RUN = textwrap.dedent("""
    import json, os, sys, threading, time
    from nion.swift import Facade
    from nionui_app.nionswift import main
    app = main.main([], {"qt": None})
    def later():
        steps = json.loads(sys.argv[1])
        q = os.path.expanduser("~/.cache/nomad-open")
        for wait, path in steps:
            time.sleep(wait)
            if path:
                os.makedirs(q, exist_ok=True)
                json.dump({"path": path}, open(os.path.join(q, f"{time.time_ns()}.json"), "w"))
        api = Facade.get_api("~1.0", "~1.0")
        windows = [w for w in api.application.document_windows if hasattr(w._document_controller, "receive_files")]
        def report():
            json.dump({"items": [(d.title, list(d.xdata.data_shape)) for d in api.library.data_items],
                       "queue": sorted(os.listdir(q)) if os.path.isdir(q) else []}, open(sys.argv[2], "w"))
            os._exit(0)
        windows[0].queue_task(report) if windows else os._exit(3)
    threading.Thread(target=later, daemon=True).start()
    app.run()
""")


@pytest.fixture()
def home(tmp_path):
    h = tmp_path / "home"
    plug = h / "Documents" / "Nion" / "Swift" / "PlugIns"
    plug.mkdir(parents=True)
    shutil.copytree(HERE.parent / "PlugIns" / "nomad_open", plug / "nomad_open")
    (h / "work").mkdir()
    up = h / "uploads" / "U1"
    up.mkdir(parents=True)
    data = np.random.default_rng(0).poisson(3, (4, 5, 16, 16)).astype(np.float32)
    meta = {"title": "4D scan", "collection_dimension_count": 2, "datum_dimension_count": 2,
            "spatial_calibrations": [{"offset": 0, "scale": 0.1, "units": "nm"}] * 2 + [{"scale": 1, "units": ""}] * 2}
    np.save(up / "scan.npy", data)
    (up / "scan.json").write_text(json.dumps(meta))
    buf = io.BytesIO()
    np.save(buf, data)
    with zipfile.ZipFile(up / "zipped.zip", "w") as z:
        z.writestr("zipped.npy", buf.getvalue())
        z.writestr("zipped.json", json.dumps(dict(meta, title="zipped scan")))
    return h


def run(home, steps, tmp_path, timeout=150):
    out = tmp_path / "result.json"
    env = dict(os.environ, HOME=str(home), QT_QPA_PLATFORM="offscreen")
    script = tmp_path / "run.py"
    script.write_text(RUN)
    p = subprocess.run([sys.executable, str(script), json.dumps(steps), str(out)], env=env, timeout=timeout,
                       capture_output=True, text=True)
    assert out.exists(), p.stdout[-3000:] + p.stderr[-3000:]
    return json.loads(out.read_text()), p.stdout + p.stderr


def test_queued_before_start_and_during(home, tmp_path):
    up = home / "uploads" / "U1"
    q = home / ".cache" / "nomad-open"
    q.mkdir(parents=True)
    for i, name in enumerate(["scan.npy", "zipped.zip", "scan.json"]):     # queued before Nion Swift starts
        (q / f"{i:03d}.json").write_text(json.dumps({"path": str(up / name)}))
    result, log = run(home, [[25, str(up / "scan.npy")], [5, None]], tmp_path)
    assert [t for t, _ in result["items"]] == ["4D scan", "zipped scan", "4D scan", "4D scan"], log
    assert all(shape == [4, 5, 16, 16] for _, shape in result["items"])
    assert result["queue"] == ["unpacked"]
    assert (home / "work" / "Nion Swift" / "NOMAD.nsproj").exists()          # default project in ~/work
    # a new session (fresh profile) opens the same project again, with the items of before
    shutil.rmtree(home / ".local", ignore_errors=True)
    result, log = run(home, [[20, None]], tmp_path)
    assert len(result["items"]) == 4, log


def test_open_project(home, tmp_path):
    result, _ = run(home, [[15, str(home / "uploads" / "U1" / "scan.npy")], [5, None]], tmp_path)
    proj = home / "uploads" / "U1" / "proj"
    shutil.copytree(home / "work" / "Nion Swift", proj)
    d = json.loads((proj / "NOMAD.nsproj").read_text())
    d["uuid"] = "6f1c0d9e-0000-4000-8000-000000000001"
    (proj / "NOMAD.nsproj").rename(proj / "Shared.nsproj")
    (proj / "Shared.nsproj").write_text(json.dumps(d))
    q = home / ".cache" / "nomad-open"
    (q / "000.json").write_text(json.dumps({"path": str(proj / "Shared.nsproj")}))
    (q / "001.json").write_text(json.dumps({"path": str(home / "uploads" / "U1" / "zipped.zip")}))
    result, log = run(home, [[25, None]], tmp_path)
    assert "Loading project " + str(proj / "Shared.nsproj") in log
    assert [t for t, _ in result["items"]] == ["4D scan", "zipped scan"], log       # the shared project + the zip
    assert result["queue"] == ["unpacked"]
