#!/usr/bin/env python3
"""Minimal local dashboard for labctl.

Stdlib only, no external dependencies. Talks to LXD the same way the rest
of labctl does — by shelling out to the `lxc` CLI — rather than the raw LXD
REST API, to avoid any certificate/auth setup. Binds to 127.0.0.1 only.
"""
import json
import os
import subprocess
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

HOST = "127.0.0.1"
PORT = 8765

DASHBOARD_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(DASHBOARD_DIR)
CUSTOM_IMAGES_FILE = os.path.join(PROJECT_DIR, "custom_images.txt")
INDEX_HTML_FILE = os.path.join(DASHBOARD_DIR, "index.html")

# Kept in sync with lib/config.sh's APPROVED_IMAGES.
APPROVED_IMAGES_BUILTIN = [
    "ubuntu:22.04",
    "ubuntu:24.04",
    "ubuntu:25.04",
    "images:debian/12",
    "images:rockylinux/9",
    "images:alpine/3.22",
]


def run_lxc(args):
    return subprocess.run(["lxc"] + args, capture_output=True, text=True)


def lxc_json(args):
    result = run_lxc(args + ["--format", "json"])
    if result.returncode != 0:
        return None, result.stderr.strip()
    try:
        return json.loads(result.stdout), None
    except json.JSONDecodeError:
        return None, "could not parse lxc output as JSON"


def get_approved_images():
    images = list(APPROVED_IMAGES_BUILTIN)
    if os.path.isfile(CUSTOM_IMAGES_FILE):
        with open(CUSTOM_IMAGES_FILE) as f:
            for line in f:
                line = line.strip()
                if line:
                    images.append(line)
    return images


def add_approved_image(image):
    if image in get_approved_images():
        return False
    with open(CUSTOM_IMAGES_FILE, "a") as f:
        f.write(image + "\n")
    return True


def detect_shell(name):
    result = run_lxc(["exec", name, "--", "which", "bash"])
    return "bash" if result.returncode == 0 else "sh"


EXEC_TIMEOUT_SECONDS = 30


def extract_ipv4(container):
    state = container.get("state") or {}
    network = state.get("network") or {}
    for iface, info in network.items():
        if iface == "lo":
            continue
        for addr in info.get("addresses", []):
            if addr.get("family") == "inet":
                return addr.get("address", "")
    return ""


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass  # keep stdout quiet

    def _send_json(self, obj, status=200):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _send_html(self, html, status=200):
        body = html.encode()
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    _ASSET_CONTENT_TYPES = {
        ".svg": "image/svg+xml",
        ".png": "image/png",
        ".jpg": "image/jpeg",
        ".jpeg": "image/jpeg",
        ".ico": "image/x-icon",
    }

    def _serve_asset(self, relative_path):
        assets_dir = os.path.join(DASHBOARD_DIR, "assets")
        full_path = os.path.normpath(os.path.join(assets_dir, relative_path))
        if not full_path.startswith(assets_dir + os.sep):
            self._send_json({"error": "not found"}, 404)
            return
        ext = os.path.splitext(full_path)[1].lower()
        content_type = self._ASSET_CONTENT_TYPES.get(ext, "application/octet-stream")
        try:
            with open(full_path, "rb") as f:
                body = f.read()
        except (FileNotFoundError, IsADirectoryError):
            self._send_json({"error": "not found"}, 404)
            return
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _read_json_body(self):
        length = int(self.headers.get("Content-Length", 0) or 0)
        raw = self.rfile.read(length) if length else b""
        try:
            return json.loads(raw) if raw else {}
        except json.JSONDecodeError:
            return {}

    def do_GET(self):
        path = urlparse(self.path).path

        if path == "/":
            try:
                with open(INDEX_HTML_FILE) as f:
                    self._send_html(f.read())
            except FileNotFoundError:
                self._send_html("<h1>dashboard/index.html missing</h1>", 500)
            return

        if path.startswith("/assets/"):
            self._serve_asset(path[len("/assets/"):])
            return

        if path == "/api/containers":
            data, error = lxc_json(["list"])
            if error is not None:
                self._send_json({"error": error}, 500)
                return
            containers = [
                {
                    "name": c.get("name"),
                    "status": c.get("status"),
                    "type": c.get("type"),
                    "ip": extract_ipv4(c),
                    "image_os": (c.get("config") or {}).get("image.os", ""),
                    "image_release": (c.get("config") or {}).get("image.release", ""),
                }
                for c in data
            ]
            self._send_json(containers)
            return

        if path == "/api/images":
            self._send_json(get_approved_images())
            return

        self._send_json({"error": "not found"}, 404)

    def do_POST(self):
        path = urlparse(self.path).path
        parts = [p for p in path.split("/") if p]
        body = self._read_json_body()

        # /api/containers/<name>/start|stop|restart
        if len(parts) == 4 and parts[0:2] == ["api", "containers"] and parts[3] in ("start", "stop", "restart"):
            name, action = parts[2], parts[3]
            result = run_lxc([action, name])
            if result.returncode != 0:
                self._send_json({"error": result.stderr.strip()}, 500)
                return
            self._send_json({"ok": True})
            return

        # /api/containers/<name>/exec — runs one command, no interactive shell.
        if len(parts) == 4 and parts[0:2] == ["api", "containers"] and parts[3] == "exec":
            name = parts[2]
            cmd = (body.get("cmd") or "").strip()
            if not cmd:
                self._send_json({"error": "cmd is required"}, 400)
                return
            shell = detect_shell(name)
            try:
                result = subprocess.run(
                    ["lxc", "exec", name, "--", shell, "-c", cmd],
                    capture_output=True, text=True, timeout=EXEC_TIMEOUT_SECONDS,
                )
            except subprocess.TimeoutExpired:
                self._send_json({"error": f"command timed out after {EXEC_TIMEOUT_SECONDS}s"}, 504)
                return
            self._send_json({
                "ok": result.returncode == 0,
                "exit_code": result.returncode,
                "stdout": result.stdout,
                "stderr": result.stderr,
            })
            return

        if path == "/api/images":
            image = (body.get("image") or "").strip()
            if not image:
                self._send_json({"error": "image is required"}, 400)
                return
            added = add_approved_image(image)
            self._send_json({"ok": True, "added": added})
            return

        self._send_json({"error": "not found"}, 404)

    def do_DELETE(self):
        parts = [p for p in urlparse(self.path).path.split("/") if p]

        # /api/containers/<name>
        if len(parts) == 3 and parts[0:2] == ["api", "containers"]:
            result = run_lxc(["delete", parts[2], "--force"])
            if result.returncode != 0:
                self._send_json({"error": result.stderr.strip()}, 500)
                return
            self._send_json({"ok": True})
            return

        self._send_json({"error": "not found"}, 404)


def main():
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    print(f"labctl dashboard running at http://{HOST}:{PORT}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
