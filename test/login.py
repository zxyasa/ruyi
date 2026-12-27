"""一键登录走全程:假 OpenRouter + 假浏览器。查换 key 时验没验 PKCE、state 不对理不理、不同意、超时。
跑:python3 test/login.py [程序路径]"""
import base64
import hashlib
import json
import subprocess
import sys
import threading
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlencode, urlparse

APP = sys.argv[1] if len(sys.argv) > 1 else str(Path(__file__).parent.parent / "build/如意.app/Contents/MacOS/Ruyi")
seen: dict = {}


class Site(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_POST(self):
        b = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        h = base64.urlsafe_b64encode(hashlib.sha256(b["code_verifier"].encode()).digest()).decode().rstrip("=")
        ok = self.path == "/api/v1/auth/keys" and b["code"] == "good" and h == seen["code_challenge"][0] and b["code_challenge_method"] == "S256"
        out = json.dumps({"key": "sk-fake"} if ok else {"error": "no"}).encode()
        self.send_response(200 if ok else 403); self.send_header("Content-Length", str(len(out))); self.end_headers(); self.wfile.write(out)


def knock(u: str) -> int:
    try: return urllib.request.urlopen(u, timeout=5).status
    except urllib.error.HTTPError as e: return e.code


def run(acts, wait: int = 20) -> tuple[str, list[int]]:
    p = subprocess.Popen([APP, "--login-test", f"http://127.0.0.1:{srv.server_port}/api/v1", str(wait)], stdout=subprocess.PIPE, text=True)
    u = urlparse(p.stdout.readline().split(" ", 1)[1].strip()); q = parse_qs(u.query); seen.clear(); seen.update(q)
    back, st = q["callback_url"][0], q["state"][0]; got = [knock(f"{back.replace('/callback', a[0])}?{urlencode({k: st if v == 'STATE' else v for k, v in a[1].items()})}") for a in acts]
    out = p.communicate(timeout=30)[0].strip(); return out, got


srv = HTTPServer(("127.0.0.1", 0), Site); threading.Thread(target=srv.serve_forever, daemon=True).start()
good = ("/callback", {"code": "good", "state": "STATE"}); bad = []
for name, acts, wait, want, codes in [
    ("顺利登录", [good], 20, "✅ key sk-fake", [200]),
    ("先来假的再来真的", [("/favicon.ico", {}), ("/callback", {"code": "evil", "state": "x"}), good], 20, "✅ key sk-fake", [404, 404, 200]),
    ("码被拒", [("/callback", {"code": "old", "state": "STATE"})], 20, "❌", [200]),
    ("不同意", [("/callback", {"error": "access_denied", "state": "STATE"})], 20, "❌", [200]),
    ("别人冒充说不同意,不理,接着等", [("/callback", {"error": "access_denied"}), good], 20, "✅ key sk-fake", [404, 200]),
    ("没人登录", [], 2, "❌", []),
]:
    out, got = run(acts, wait); ok = out.startswith(want) and got == codes; print("✅" if ok else "❌", name, out, got); bad += [] if ok else [name]
sys.exit(bool(bad))
