"""Serve local design previews with enough backlog for image galleries."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import argparse

parser = argparse.ArgumentParser()
parser.add_argument('--port', type=int, default=4312)
args = parser.parse_args()

class PreviewServer(ThreadingHTTPServer):
    request_queue_size = 128
    daemon_threads = True

handler = partial(SimpleHTTPRequestHandler, directory=str(Path(__file__).resolve().parent))
with PreviewServer(('127.0.0.1', args.port), handler) as server:
    print(f'Preview: http://127.0.0.1:{args.port}/', flush=True)
    server.serve_forever()
