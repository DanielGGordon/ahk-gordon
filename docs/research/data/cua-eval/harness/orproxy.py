#!/usr/bin/env python3
"""orproxy.py PORT LOGFILE -- local pass-through from Codex to OpenRouter (CUA eval harness).

Adds provider:{only:[fireworks], allow_fallbacks:false} to every JSON request body, so every call of
deepseek/deepseek-v4.1-flash-1214 is served by Fireworks (full precision) and never falls back to another
host. Streams the response back unchanged and logs one JSON line per call: status, response id, usage
(OpenRouter's usage carries the cost in USD). The key comes from Codex's Authorization header; it is never logged.
"""
import http.client, http.server, json, sys, time, threading

PORT, LOG = int(sys.argv[1]), sys.argv[2]
UP = "openrouter.ai"
PROVIDER = {"only": ["fireworks"], "allow_fallbacks": False}
lock = threading.Lock()


def log(rec):
    with lock, open(LOG, "a") as f:
        f.write(json.dumps(rec) + "\n")


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _go(self, method):
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n) if n else b""
        model = None
        if body and "json" in (self.headers.get("Content-Type") or ""):
            try:
                j = json.loads(body)
                if isinstance(j, dict) and "model" in j:
                    j["provider"] = PROVIDER
                    model = j.get("model")
                    body = json.dumps(j).encode()
            except Exception:
                pass
        hdrs = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "content-length", "connection", "accept-encoding")}
        hdrs["Content-Length"] = str(len(body))
        t0 = time.time()
        c = http.client.HTTPSConnection(UP, timeout=600)
        c.request(method, self.path, body=body, headers=hdrs)
        r = c.getresponse()
        self.send_response(r.status)
        for k, v in r.getheaders():
            if k.lower() not in ("transfer-encoding", "content-length", "connection", "content-encoding"):
                self.send_header(k, v)
        self.send_header("Transfer-Encoding", "chunked")
        self.send_header("Connection", "close")
        self.end_headers()
        buf, tail, gone = b"", b"", False
        while True:
            chunk = r.read1(65536)
            if not chunk:
                break
            tail = (tail + chunk)[-400000:]
            if len(buf) < 4000:
                buf += chunk
            if not gone:
                try:
                    self.wfile.write(b"%x\r\n%s\r\n" % (len(chunk), chunk))
                    self.wfile.flush()
                except OSError:
                    gone = True      # the client hung up early; keep reading so the call is still logged
        if not gone:
            try:
                self.wfile.write(b"0\r\n\r\n")
                self.wfile.flush()
            except OSError:
                gone = True
        rec = {"client_gone": gone, "t": round(t0, 3), "s": round(time.time() - t0, 2), "method": method, "path": self.path, "status": r.status, "model": model}
        # usage: the response.completed event (streamed) or the whole JSON body
        text = tail.decode("utf-8", "replace")
        for line in reversed(text.splitlines()):
            if line.startswith("data:") and '"usage"' in line:
                try:
                    d = json.loads(line[5:].strip())
                    resp = d.get("response", d)
                    rec.update(id=resp.get("id"), usage=resp.get("usage"), provider=resp.get("provider"), resp_model=resp.get("model"))
                    break
                except Exception:
                    pass
        else:
            try:
                d = json.loads(text)
                rec.update(id=d.get("id"), usage=d.get("usage"), provider=d.get("provider"), resp_model=d.get("model"))
            except Exception:
                pass
        if r.status >= 400:
            rec["error_body"] = buf[:2000].decode("utf-8", "replace")
        log(rec)
        self.close_connection = True

    def do_POST(self):
        self._go("POST")

    def do_GET(self):
        self._go("GET")


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
