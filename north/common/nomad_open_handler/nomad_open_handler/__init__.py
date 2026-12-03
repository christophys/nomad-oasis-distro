"""Jupyter Server extension of the NOMAD desktop tools (NORTH: Nion Swift, Fiji, VESTA).

NOMAD starts a tool from a file with ``.../<tool>/<path_prefix>/uploads/<upload_id>/<path in the upload>``; the
upload is mounted at ``~/uploads/<upload_id>``. With ``path_prefix: open`` the request comes here: the file is
queued (``NOMAD_OPEN_QUEUE``, default ``~/.cache/nomad-open``) for the program of the desktop (the Nion Swift
plug-in ``nomad_open``, or ``nomad_open_desktop`` for Fiji and VESTA), and the browser is sent to the desktop
(``NOMAD_OPEN_REDIRECT``, default ``desktop/``). Files with a suffix in ``NOMAD_OPEN_LAB_SUFFIXES`` (default
``.ipynb``) are not queued but shown in JupyterLab (``lab/tree/<path>``).
"""
from __future__ import annotations

import html
import json
import os
import pathlib
import time
import uuid

import tornado.web
from jupyter_server.base.handlers import JupyterHandler
from jupyter_server.utils import url_escape, url_path_join


def lab_suffixes() -> set[str]:
    return {s.strip().lower() for s in os.environ.get("NOMAD_OPEN_LAB_SUFFIXES", ".ipynb").split(",") if s.strip()}


def queue_dir() -> pathlib.Path:
    return pathlib.Path(os.environ.get("NOMAD_OPEN_QUEUE", "~/.cache/nomad-open")).expanduser()


def resolve(rel: str) -> pathlib.Path | None:
    """The file below the home folder (the mount path of the tool), or None."""
    home = pathlib.Path.home().resolve()
    target = (home / rel.lstrip("/")).resolve()
    if target != home and home not in target.parents:
        return None
    return target


def queue(path: pathlib.Path) -> pathlib.Path:
    q = queue_dir()
    q.mkdir(parents=True, exist_ok=True)
    name = f"{time.time_ns():020d}-{uuid.uuid4().hex[:8]}"
    tmp = q / f".{name}.tmp"
    tmp.write_text(json.dumps({"path": str(path), "time": time.time()}))
    final = q / f"{name}.json"
    tmp.rename(final)                       # the plug-in only reads complete requests
    return final


class OpenHandler(JupyterHandler):
    @tornado.web.authenticated
    def get(self, rel: str):
        target = resolve(rel)
        if target is None or not target.is_file():
            self.set_status(404)
            self.finish(f"<p>File not found in this tool: <code>{html.escape(rel)}</code></p>")
            return
        if target.suffix.lower() in lab_suffixes():
            rel_home = target.relative_to(pathlib.Path.home().resolve()).as_posix()
            self.redirect(url_path_join(self.base_url, "lab", "tree", url_escape(rel_home)))
            return
        queue(target)
        self.redirect(url_path_join(self.base_url, os.environ.get("NOMAD_OPEN_REDIRECT", "desktop/")))


def _jupyter_server_extension_points():
    return [{"module": "nomad_open_handler"}]


def _load_jupyter_server_extension(serverapp):
    web_app = serverapp.web_app
    pattern = url_path_join(web_app.settings["base_url"], "open/(.*)")
    web_app.add_handlers(".*$", [(pattern, OpenHandler)])
    serverapp.log.info("nomad_open_handler: %s -> Nion Swift", pattern)
