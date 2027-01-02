#!/usr/bin/env python3
"""Print this phone's model, e.g. "Pixel 9 Pro XL", as its own browser reports it.

Nothing passed into the VM names the phone. The Terminal app opens web addresses for the guest
and reaches the guest's ports as localhost, where Chrome gives its model to a page that asks.
Exits 1, printing nothing on stdout, if the app or the browser doesn't play along.
PHONE_SOCKET and PHONE_TIMEOUT are overridden only by install/tests/.
"""
import http.server
import os
import re
import socket
import sys
import threading

SOCKET = os.environ.get("PHONE_SOCKET", "/run/url_forwarder/url_forwarder.sock")
TIMEOUT = float(os.environ.get("PHONE_TIMEOUT", "60"))
PORT = 8765
found = []
done = threading.Event()


class Page(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        model = (self.headers.get("Sec-CH-UA-Model") or "").strip('"')
        # (a browser inside the VM isn't the phone's)
        if "Android" in (self.headers.get("User-Agent") or "") and re.fullmatch(r"[\w ()+.-]{1,40}", model):
            found.append(model)
        self.send_response(200)
        for name, value in (("Content-Type", "text/html"), ("Accept-CH", "Sec-CH-UA-Model"),
                            ("Critical-CH", "Sec-CH-UA-Model"), ("Cache-Control", "no-store")):
            self.send_header(name, value)
        self.end_headers()
        said = b"read" if found else b"couldn't read"
        self.wfile.write(b"<p>The desktop installer %s this phone's model. You can close this tab.</p>" % said)
        if found:
            done.set()   # after the reply: the program ends as soon as this is set

    def log_message(self, *args):
        pass


def main():
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Page)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as app:
        app.settimeout(TIMEOUT)   # the app may first ask whether to open links in Android
        app.connect(SOCKET)
        app.sendall(b"http://localhost:%d/" % PORT)
        app.shutdown(socket.SHUT_WR)
        if app.recv(64).strip() != b"OK":
            return 1
    if not done.wait(TIMEOUT):
        return 1
    print(found[0])
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except OSError as e:
        print(f"phone-model: {e}", file=sys.stderr)
        sys.exit(1)
