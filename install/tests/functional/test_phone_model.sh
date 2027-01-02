#!/bin/bash
# FUNCTIONAL TEST -- files/phone-model.py against a stand-in for the Terminal app's URL socket,
# which answers and then loads the page the way the phone's browser would.
#
# No -e: assert_* tallies each result and lets the later checks still run.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../lib/testlib.sh

echo "test_phone_model:"

SCRIPT="$(cd ../.. && pwd)/files/phone-model.py"
export PHONE_SOCKET="$SCRATCH/app.sock" PHONE_TIMEOUT=3
cat > "$SCRATCH/app.py" <<'APP'
import socket, sys, urllib.request
path, reply, agent, model = sys.argv[1:]
s = socket.socket(socket.AF_UNIX)
s.bind(path)
s.listen()
c, _ = s.accept()
url = c.recv(200).decode()
c.sendall(reply.encode() + b"\n")
c.close()
if reply == "OK":
    urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": agent, "Sec-CH-UA-Model": model}))
APP
# ask <reply> <user agent> <model header>
ask() {
  rm -f "$PHONE_SOCKET"
  python3 "$SCRATCH/app.py" "$PHONE_SOCKET" "$@" 2>/dev/null &
  local app=$!
  for _ in $(seq 50); do [ -S "$PHONE_SOCKET" ] && break; sleep 0.1; done
  out="$(python3 "$SCRIPT" 2>/dev/null)"; rc=$?
  kill "$app" 2>/dev/null; wait "$app" 2>/dev/null
  echo "$rc $out"
}

assert_eq "the model the phone's browser gives is printed" \
  "$(ask OK 'Mozilla/5.0 (Linux; Android 10; K)' '"Pixel 9 Pro XL"')" "0 Pixel 9 Pro XL"
assert_eq "a browser inside the VM is not taken for the phone" \
  "$(ask OK 'Mozilla/5.0 (X11; Linux x86_64)' '"Pixel 9 Pro XL"')" "1 "
assert_eq "nothing is printed if the app won't open links" "$(ask DISABLED x x)" "1 "
rm -f "$PHONE_SOCKET"
assert_failure "...or has no socket" -- python3 "$SCRIPT"

summarize_and_exit
