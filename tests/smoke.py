"""Runs the real bot against a fake Telegram server: it must start, schedule
the hourly traffic check and answer /start. Usage: venv/bin/python tests/smoke.py"""
import json
import os
import pathlib
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest import mock

os.environ.update(TELEGRAM_TOKEN="1:a", HETZNER_API_TOKEN="x", ADMIN_ID="7")
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
os.chdir(tempfile.mkdtemp())

CHAT = {"id": 7, "type": "private"}
USER = {"id": 7, "is_bot": False, "first_name": "a"}
START = {"update_id": 1, "message": {
    "message_id": 1, "date": 1, "chat": CHAT, "from": USER, "text": "/start",
    "entities": [{"type": "bot_command", "offset": 0, "length": 6}]}}
updates = [START]
sent, jobs = [], []


class FakeTelegram(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        method, result = self.path.rsplit("/", 1)[-1], True
        if method == "getMe":
            result = {"id": 1, "is_bot": True, "first_name": "b", "username": "b"}
        elif method == "getUpdates":
            time.sleep(0.2)
            result = [updates.pop()] if updates else []
        elif method == "sendMessage":
            sent.append(method)
            result = {"message_id": 2, "date": 1, "chat": CHAT, "text": "x"}
        body = json.dumps({"ok": True, "result": result}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def watch():
    deadline = time.time() + 30
    while time.time() < deadline and not (sent and jobs):
        time.sleep(0.2)
    ok = bool(sent and jobs)
    print(f"Python {sys.version.split()[0]}: replied={bool(sent)} scheduled={bool(jobs)}", flush=True)
    os._exit(0 if ok else 1)


server = ThreadingHTTPServer(("127.0.0.1", 0), FakeTelegram)
threading.Thread(target=server.serve_forever, daemon=True).start()

import main  # noqa: E402  (needs the env vars above)

real_builder = main.Application.builder
real_start = main.AsyncIOScheduler.start


def start(self, *args, **kwargs):
    real_start(self, *args, **kwargs)
    jobs.extend(self.get_jobs())


threading.Thread(target=watch, daemon=True).start()
with mock.patch.object(main, "check_hetzner_token"), \
        mock.patch.object(main.AsyncIOScheduler, "start", start), \
        mock.patch.object(main.Application, "builder", lambda: real_builder().base_url(
            f"http://127.0.0.1:{server.server_port}/bot")):
    main.main()
sys.exit("the bot stopped by itself")
