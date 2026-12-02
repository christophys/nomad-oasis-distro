"""Nion Swift plug-in: opens the files NOMAD asks for.

When the Nion Swift tool of NOMAD (NORTH) is started from a file, the Jupyter server of the container receives
``/open/uploads/<upload_id>/<path>`` and writes a request (a small JSON file) into the queue folder
(``NOMAD_OPEN_QUEUE``, default ``~/.cache/nomad-open``). This plug-in watches the folder and, in the user interface
thread of Nion Swift,

* opens Nion Swift projects (``.nsproj``) as the current project,
* unpacks zipped Nion exports (``.zip`` with ``.npy`` + ``.json``) and imports the ``.npy`` (its ``.json`` is read
  as metadata),
* imports all other files (``.npy`` with ``.json``, ``.ndata1``, TIFF, PNG, DM3/DM4, HDF5 ... whatever the installed
  import handlers read)

and shows the imported item. Requests that arrive before Nion Swift has a window are kept until it has one.

In the NOMAD container the home folder (and so the Nion Swift profile) is new at every start, and Nion Swift would
ask for a project each time. If no project is open shortly after the start, the plug-in opens the project
``NOMAD_NIONSWIFT_PROJECT`` (default ``~/work/Nion Swift/NOMAD.nsproj``, in the user's persistent NORTH folder;
created if missing) and closes the project chooser.
"""
from __future__ import annotations

import json
import logging
import os
import pathlib
import threading
import time
import zipfile

QUEUE = pathlib.Path(os.environ.get("NOMAD_OPEN_QUEUE", "~/.cache/nomad-open")).expanduser()
POLL_S = 0.5
STALE_S = 10.0              # a taken request not done after this time (its window closed) is queued again
DEFAULT_PROJECT_DELAY_S = 3.0


def default_project_path() -> pathlib.Path:
    env = os.environ.get("NOMAD_NIONSWIFT_PROJECT")
    if env:
        return pathlib.Path(env).expanduser()
    work = pathlib.Path("~/work").expanduser()
    return (work if work.is_dir() else pathlib.Path.home()) / "Nion Swift" / "NOMAD.nsproj"
logger = logging.getLogger("nomad_open")


def _unpack_zip(path: pathlib.Path) -> pathlib.Path:
    """``.npy`` of a zipped Nion export, unpacked (with its ``.json``) next to the queue."""
    with zipfile.ZipFile(path) as z:
        names = [n for n in z.namelist() if not n.endswith("/") and "__MACOSX" not in n]
        npy = [n for n in names if n.lower().endswith(".npy")]
        if len(npy) != 1:
            raise ValueError(f"{path.name}: expected one .npy in the zip, found {len(npy)}")
        stem = os.path.splitext(npy[0])[0]
        js = sorted((n for n in names if n.lower().endswith(".json")), key=lambda n: os.path.splitext(n)[0] != stem)
        target = QUEUE / "unpacked" / path.stem
        target.mkdir(parents=True, exist_ok=True)
        out = target / os.path.basename(npy[0])
        with z.open(npy[0]) as src, open(out, "wb") as dst:
            while chunk := src.read(1 << 24):
                dst.write(chunk)
        if js:
            (target / (out.stem + ".json")).write_bytes(z.read(js[0]))
    return out


def files_to_import(path: pathlib.Path) -> list[pathlib.Path]:
    """What to give Nion Swift's import for the requested file."""
    suffix = path.suffix.lower()
    if suffix == ".zip":
        return [_unpack_zip(path)]
    if suffix == ".json" and path.with_suffix(".npy").exists():       # metadata of a Nion export: open its data
        return [path.with_suffix(".npy")]
    return [path]


def take_requests() -> list[pathlib.Path]:
    """Request files of the queue, renamed so that they are handled once."""
    taken = []
    for req in sorted(QUEUE.glob("*.json")):
        dst = req.with_suffix(".taken")
        try:
            req.rename(dst)
            os.utime(dst)            # time of taking, for STALE_S
            taken.append(dst)
        except OSError:
            pass
    return taken


def requeue_stale() -> None:
    now = time.time()
    for req in QUEUE.glob("*.taken"):
        try:
            if now - req.stat().st_mtime > STALE_S:
                put_back(req)
        except OSError:
            pass


def put_back(req: pathlib.Path) -> None:
    try:
        req.rename(req.with_suffix(".json"))
    except OSError:
        pass


def document_controllers(api) -> list:
    """Nion Swift windows that show a project (the list of the Facade also has other windows)."""
    return [w._document_controller for w in api.application.document_windows
            if hasattr(w._document_controller, "receive_files")]


class NomadOpenExtension:
    extension_id = "nomad.open"

    def __init__(self, api_broker):
        self.__api = api_broker.get_api(version="~1.0")
        self.__stop = threading.Event()
        QUEUE.mkdir(parents=True, exist_ok=True)
        for req in QUEUE.glob("*.taken"):         # left over from an earlier Nion Swift session: try again
            put_back(req)
        self.__no_project_since = None
        self.__pause_until = 0.0
        self.__default_project_done = False
        self.__thread = threading.Thread(target=self.__poll, name="nomad-open", daemon=True)
        self.__thread.start()

    def close(self):
        self.__stop.set()

    def __poll(self):
        while not self.__stop.wait(POLL_S):
            try:
                controllers = document_controllers(self.__api)
                if not controllers:
                    self.__maybe_open_default_project()
                    continue
                self.__no_project_since = None
                if time.monotonic() < self.__pause_until:
                    continue
                requeue_stale()
                reqs = take_requests()
                if reqs:
                    controllers[0].queue_task(lambda reqs=reqs: self.__handle(reqs))
            except Exception:  # noqa: BLE001
                logger.exception("NOMAD open: polling failed")

    def __maybe_open_default_project(self):
        if self.__default_project_done:
            return
        app = self.__api.application._application
        if not app.windows:                       # still starting (or "Locating Existing Projects" not shown yet)
            return
        now = time.monotonic()
        if self.__no_project_since is None:
            self.__no_project_since = now
            return
        if now - self.__no_project_since < DEFAULT_PROJECT_DELAY_S:
            return
        self.__default_project_done = True
        app.event_loop.call_soon_threadsafe(self.__open_default_project)

    def __open_default_project(self):
        app = self.__api.application._application
        if any(hasattr(w, "receive_files") for w in app.windows):     # the user opened one in the meantime
            return
        path = default_project_path()
        try:
            profile = app.profile
            if path.exists():
                reference = profile.open_project(path)
            else:
                reference = profile.create_project(path.parent, path.stem)
            if not reference:
                return
            others = [w for w in app.windows if not hasattr(w, "receive_files")]
            app.switch_project_reference(reference)
            for w in others:                       # the project chooser
                try:
                    w.queue_request_close()
                except Exception:  # noqa: BLE001
                    pass
            print(f"NOMAD open: project {path}", flush=True)
        except Exception:  # noqa: BLE001
            logger.exception("NOMAD open: cannot open the default project %s", path)

    def __switch_project(self, path: pathlib.Path):
        app = self.__api.application._application
        try:
            reference = app.profile.open_project(path)
            if reference:
                app.open_project_reference(reference)
            print(f"NOMAD open: {path}", flush=True)
        except Exception:  # noqa: BLE001
            logger.exception("NOMAD open: cannot open the project %s", path)

    def __handle(self, reqs):
        controllers = document_controllers(self.__api)
        if not controllers:
            for req in reqs:
                put_back(req)
            return
        controller = controllers[0]
        for k, req in enumerate(reqs):
            try:
                path = pathlib.Path(json.loads(req.read_text())["path"])
                if path.suffix.lower() == ".nsproj":
                    # switching the project closes this window: switch from the application's event loop, and
                    # leave the remaining requests for the window of the new project
                    app = self.__api.application._application
                    self.__pause_until = time.monotonic() + 3.0
                    app.event_loop.call_soon(self.__switch_project, path)
                    for rest in reqs[k + 1:]:
                        put_back(rest)
                    req.unlink()
                    return
                else:
                    display_items = controller.receive_files([str(p) for p in files_to_import(path)])
                    if display_items:
                        controller.show_display_item(display_items[0])
                        controller.select_display_items_in_data_panel(display_items)
                print(f"NOMAD open: {path}", flush=True)
            except Exception:  # noqa: BLE001
                logger.exception("NOMAD open: cannot open the request %s", req)
            finally:
                try:
                    req.unlink()
                except OSError:
                    pass
