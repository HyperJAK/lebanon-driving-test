"""Local dev server with caching disabled, so edited files always reload.  Usage: python tools/serve.py [port]"""
import http.server, os, sys
from functools import partial

class NoCache(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
print(f'Serving on http://localhost:{port}')
http.server.ThreadingHTTPServer(('', port), partial(NoCache, directory=root)).serve_forever()
