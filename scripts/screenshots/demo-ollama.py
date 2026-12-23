#!/usr/bin/env python3
"""A stand-in for Ollama used only to take the app's screenshots: it answers
with the ready translations of the demo volumes (translations.json)."""
import json
import os
import re
import time
from difflib import get_close_matches
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL = "gemma4:12b-it-qat"


def normal(text):
    return re.sub(r"[^A-Z ]", "", text.upper()).strip()


TABLE = {normal(k): v for k, v in json.load(open(os.path.join(HERE, "translations.json"))).items()}


class Handler(BaseHTTPRequestHandler):
    def reply(self, value):
        data = json.dumps(value).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/api/version":
            self.reply({"version": "0.40.25"})
        elif self.path == "/api/tags":
            self.reply({"models": [{"name": MODEL}]})
        else:
            self.reply({"models": [{"name": MODEL, "size": 8_100_000_000, "size_vram": 8_100_000_000}]})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if self.path == "/api/show":
            return self.reply({"capabilities": ["completion"]})
        if self.path != "/api/chat":
            return self.reply({})
        lines = body["messages"][-1]["content"].split("Lines to translate:\n")[-1]
        answer = {}
        for number, text in re.findall(r"^(\d+)\. (.+)$", lines, re.M):
            close = get_close_matches(normal(text), TABLE, 1, 0.6)
            print(number, text, "->", close, flush=True)
            answer[number] = TABLE[close[0]] if close else text
        time.sleep(2.5)
        self.reply({"message": {"role": "assistant", "content": json.dumps(answer, ensure_ascii=False)}})

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("127.0.0.1", 11434), Handler).serve_forever()
