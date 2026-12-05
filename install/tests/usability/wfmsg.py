#!/usr/bin/env python3
"""wfmsg.py METHOD [JSON] -- one request to wayfire's IPC socket ($WAYFIRE_SOCKET); prints the JSON reply."""
import json, os, socket, struct, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(5)
s.connect(os.environ["WAYFIRE_SOCKET"])
data = {"method": sys.argv[1], "data": json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}}
msg = json.dumps(data).encode()
s.sendall(struct.pack("<I", len(msg)) + msg)
def rd(n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c: sys.exit("wayfire closed the connection")
        b += c
    return b
n = struct.unpack("<I", rd(4))[0]
print(rd(n).decode())
