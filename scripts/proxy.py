import http.server, urllib.request, shutil, socketserver
UP="https://archive.debian.org"
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self, head=False):
        try:
            r=urllib.request.urlopen(urllib.request.Request(UP+self.path, method="HEAD" if head else "GET"), timeout=120)
            self.send_response(r.status)
            for k in ("Content-Type","Content-Length","Last-Modified"):
                if r.headers.get(k): self.send_header(k,r.headers[k])
            self.end_headers()
            if not head: shutil.copyfileobj(r,self.wfile)
        except urllib.error.HTTPError as e:
            self.send_response(e.code); self.send_header("Content-Length","0"); self.end_headers()
    def do_HEAD(self): self.do_GET(True)
    def log_message(self,*a): pass
class S(socketserver.ThreadingMixIn, http.server.HTTPServer): daemon_threads=True
S(("0.0.0.0",8080),H).serve_forever()
