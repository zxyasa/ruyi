"""假模型:按固定步骤答,只为实测如意自己的动作(扔废纸篓:job 直接扔 / menu 右键菜单 / same 老点同一处 / tidy 整理、撤回、再做),不用真模型。
跑:先在 ~/如意测试 放 测试截图A/B/C.png;python3 test/fake_model.py job;./build.sh test 之后 open -n build/如意.app --args --source ollama,http://127.0.0.1:11599,fake --task "…" --live;人点「允许」"""
import json, os, re, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
MODE, D = sys.argv[1], os.environ.get("RUYI_TEST_DIR", "~/如意测试"); HIST, AGAIN = [], False; n = int(sys.argv[2]) if len(sys.argv) > 2 else 0
def call(tool, **a): return [{"id": f"c{n}", "function": {"name": tool, "arguments": a}}]
def step(text):
    if MODE == "tidy":      # 整理两张图再说做好了:看账单、「撤回」、「再做一次」
        if text.startswith("User's request"): return call("verdict", ok=True, result="shown", problem="")
        k, done = "图2" if AGAIN else "图", [m for m in HIST if m.get("role") == "tool"]
        return [call("new_folder", path=f"{D}/{k}"), call("file_job", job="move", folder=f"{D}/图" if AGAIN else D, files="测试截图A.png|测试截图B.png", to=f"{D}/{k}")][len(done)] if len(done) < 2 else call("done", summary="两张截图放进图文件夹了")
    if MODE == "same":      # 老点同一处:天气里反复点一个城市,看它拦不拦(第 3 个参数 = 点哪个,不给就只列清单)
        if n == 1: return call("open_app", name="Weather")
        m = re.search(rf'^#(\d+) .*{re.escape(sys.argv[3])}', text, re.M) if len(sys.argv) > 3 and "front app Weather" in text else None      # 按名字找到了才点,不许按编号瞎点
        if n < 14 and "only allowed call is done" not in text: return call("click", target=m[1]) if m else call("look", what="screen")
        return call("done", summary="测试结束")
    if MODE == "job":
        return {1: call("open_folder", path=D), 2: call("file_job", job="trash", folder=D, files="测试截图A.png|测试截图B.png")}.get(n) or call("done", summary="测试结束")
    if n == 1: return call("open_folder", path=D)
    if n == 2: return call("click", target="测试截图C.png", button="right")
    m = re.search(r'(Move to (?:Bin|Trash)|移到废纸篓|移到垃圾桶)', text)
    if m and n < 6: return call("click", target=m[1])
    return call("done", summary="测试结束")
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def out(self, o):
        b = json.dumps(o).encode(); self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self): self.out({"models": [], "version": "0"})
    def do_POST(self):
        global n, HIST, AGAIN
        j = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if "messages" not in j: return self.out({})
        n += 1; ms = j["messages"]; HIST = ms if ms[0]["role"] == "system" and len(j.get("tools", [])) > 2 else HIST; AGAIN = AGAIN or "had this done before" in str(ms[0]["content"]); last = [m for m in ms if m["role"] == "user"][-1]["content"]
        tool = [m["content"] for m in ms if m["role"] == "tool"][-1:]
        c = step(last); print(f"--- {n} 工具回话:{tool}\n{last[:1800]}\n=> {json.dumps(c, ensure_ascii=False)}", flush=True)
        self.out({"message": {"role": "assistant", "content": "", "tool_calls": c}, "prompt_eval_count": 100})
HTTPServer(("127.0.0.1", 11599), H).serve_forever()
