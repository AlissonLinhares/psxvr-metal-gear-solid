"""Local server for the VR grip editor (tools/vr-grip-editor).

Serves the editor page, the Godot project's models (read only) and reads / writes
renderers/godot/project/vr_grips.json. The launcher runs a copy of the Godot project, so each
save also goes to the project's Godot user data folder (user://vr_grips.json), which the
running game prefers and reloads.

    python tools/vr-grip-editor/server.py [--port 8765] [--no-browser]

Only listens on 127.0.0.1.
"""

import argparse
import json
import mimetypes
import os
import re
import shutil
import sys
import threading
import webbrowser
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlparse

EDITOR = Path(__file__).resolve().parent
REPOSITORY = EDITOR.parent.parent
PROJECT = REPOSITORY / "renderers" / "godot" / "project"
GRIPS = PROJECT / "vr_grips.json"
BACKUP = PROJECT / "vr_grips.json.bak"


def live_copy() -> Path | None:
    """user://vr_grips.json of the Godot project (Godot's default user data folder)."""
    appdata = os.environ.get("APPDATA")
    if not appdata:
        return None
    match = re.search(r'^config/name="(.*)"', (PROJECT / "project.godot").read_text(encoding="utf-8"), re.M)
    if not match:
        return None
    return Path(appdata) / "Godot" / "app_userdata" / match.group(1) / "vr_grips.json"

mimetypes.add_type("model/gltf-binary", ".glb")
mimetypes.add_type("model/gltf+json", ".gltf")
mimetypes.add_type("text/javascript", ".js")


def inside(root: Path, relative: str) -> Path | None:
    path = (root / relative).resolve()
    try:
        path.relative_to(root)
    except ValueError:
        return None
    return path if path.is_file() else None


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, format, *args):  # quiet: one line per save only
        pass

    def _send(self, status, body: bytes, content_type: str):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = unquote(urlparse(self.path).path)
        if path in ("/", "/index.html"):
            target = EDITOR / "index.html"
        elif path == "/api/grips":
            target = GRIPS
        elif path.startswith("/res/"):
            target = inside(PROJECT, path[len("/res/"):])
        else:
            target = inside(EDITOR, path.lstrip("/"))
        if target is None or not target.is_file():
            self._send(HTTPStatus.NOT_FOUND, b"not found", "text/plain")
            return
        content_type = mimetypes.guess_type(target.name)[0] or "application/octet-stream"
        if target.suffix == ".json":
            content_type = "application/json"
        self._send(HTTPStatus.OK, target.read_bytes(), content_type)

    def do_POST(self):
        if urlparse(self.path).path != "/api/grips":
            self._send(HTTPStatus.NOT_FOUND, b"not found", "text/plain")
            return
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length)
        try:
            data = json.loads(raw)
            if not isinstance(data, dict) or not isinstance(data.get("grips"), dict):
                raise ValueError("missing grips")
        except ValueError as error:
            self._send(HTTPStatus.BAD_REQUEST, str(error).encode(), "text/plain")
            return
        if GRIPS.exists():
            shutil.copyfile(GRIPS, BACKUP)
        temporary = GRIPS.with_suffix(".json.tmp")
        temporary.write_text(json.dumps(data, indent="\t", ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
        os.replace(temporary, GRIPS)
        print(f"saved {GRIPS} ({len(data['grips'])} grips)", flush=True)
        live = live_copy()
        if live is not None:
            live.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(GRIPS, live)
            print(f"live copy for the running game: {live}", flush=True)
        self._send(HTTPStatus.OK, b'{"ok": true}', "application/json")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--no-browser", action="store_true")
    arguments = parser.parse_args()
    server = ThreadingHTTPServer(("127.0.0.1", arguments.port), Handler)
    url = f"http://127.0.0.1:{arguments.port}/"
    print(f"VR grip editor: {url}  (Ctrl+C to stop)", flush=True)
    print(f"grips file: {GRIPS}", flush=True)
    if not arguments.no_browser:
        threading.Timer(0.5, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
