#!/usr/bin/env python3
"""Отдаёт тестовый ролик кусками, как это делает YouTube: без ответов на Range плеер Apple не играет."""
import http.server
import pathlib
import re
import sys
import urllib.parse


class Media(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        name = pathlib.PurePath(urllib.parse.urlparse(self.path).path).name
        file = pathlib.Path(sys.argv[1]) / name
        if not name or not file.is_file():
            return self.send_error(404)
        data = file.read_bytes()
        asked = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        first = int(asked[1]) if asked else 0
        last = min(int(asked[2]) if asked and asked[2] else len(data) - 1, len(data) - 1)
        self.send_response(206 if asked else 200)
        self.send_header("Content-Type", "audio/mp4" if name.endswith("m4a") else "video/mp4")
        self.send_header("Accept-Ranges", "bytes")
        if asked:
            self.send_header("Content-Range", f"bytes {first}-{last}/{len(data)}")
        self.send_header("Content-Length", str(last - first + 1))
        self.end_headers()
        self.wfile.write(data[first:last + 1])

    def log_message(self, *_):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), Media).serve_forever()
