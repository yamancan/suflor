"""Fake chat completions, stdlib. args: port reply file. Answers every question with the same reply and keeps what it was asked in the file.
A question with SLOW in it has no prepared answer, and its own answer comes word by word. One that ends in "..." is not finished, and one
with SAME in it needs no other answer. TWICE asks two things
and only one is prepared. BROKE: the account is empty.
NONE asks nothing. HANG: the one who chooses is stuck. CUT: the first answer breaks off. The first answer to one with STUCK in it never begins.
LATE: the first answer comes late and breaks off, the second is whole before that."""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
stuck, cut, late = [], [], []
port, reply, kept = int(sys.argv[1]), sys.argv[2], sys.argv[3]
class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        asked = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        with open(kept, "a") as f: f.write(json.dumps(asked["messages"], ensure_ascii=False) + "\n")
        if "BROKE" in asked["messages"][-1]["content"]: self.send_response(402); self.send_header("Content-Length", "0"); return self.end_headers()
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
        parts, system = [reply], asked["messages"][0]["content"]
        said, chooses = asked["messages"][-1]["content"].split("They said: ")[-1], "Reply with only the tag" in system
        writes = "First decide" in system
        if chooses and said.endswith("..."): parts = ["#more"]
        elif chooses and "SAME" in said: parts = ["#same"]
        elif chooses and "NONE" in said: parts = ["#none"]
        elif chooses and "TWICE" in said: parts = [reply + " #new"]
        elif "SLOW" in said:
            parts = ["#new"] if chooses else [w + " " for w in "I begin with the people and then I look at the end.".split()]
        if "STUCK" in said and writes and not stuck:
            stuck.append(1); time.sleep(7)
        begins = "LATE" in said and writes and not late
        if begins: late.append(1); time.sleep(2.6)
        elif "LATE" in said and writes: time.sleep(.2); parts = ["".join(parts)]
        if "HANG" in said and chooses: time.sleep(7)
        broken = begins or "CUT" in said and writes and not cut
        if broken: cut.append(1); parts = parts[:5]
        for part in parts:
            self.wfile.write(("data: " + json.dumps({"choices": [{"delta": {"content": part}}]}) + "\n\n").encode()); self.wfile.flush()
            if len(parts) > 1: time.sleep(.12)
        if broken: self.wfile.write(b'data: {"error": {}}\n\n')
        self.wfile.write(b"data: [DONE]\n\n")
    def log_message(self, *a): pass
ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
