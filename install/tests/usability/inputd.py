#!/usr/bin/env python3
"""inputd.py -- a virtual keyboard and pointer for a compositor with no real ones.

  inputd.py serve            run in the background; keeps the devices open
  inputd.py <command> ...    send one command to the running server:
      move X Y               pointer to this spot on the screen (1280x720)
      click [left|right]     press and release
      drag X1 Y1 X2 Y2       press at one spot, move in steps, release
      type TEXT              type one line of text (US layout; no newlines, use key Return)
      key NAME               one key, e.g. Return, Escape, alt+F4

Why not wlrctl or wtype: their virtual devices vanish as soon as the command
ends, so a headless desktop (no real keyboard) never gives windows keyboard
focus, and neither can hold a button down.
"""
import os, socket, subprocess, sys, tempfile, time

SOCK = os.environ.get("INPUTD_SOCK", "/tmp/inputd.sock")
W, H = int(os.environ.get("SCREEN_W", 1280)), int(os.environ.get("SCREEN_H", 720))
HERE = os.path.dirname(os.path.abspath(__file__))
BTN = {"left": 0x110, "right": 0x111, "middle": 0x112}
KEYMAP = ('xkb_keymap { xkb_keycodes { include "evdev+aliases(qwerty)" }; xkb_types { include "complete" };'
          ' xkb_compat { include "complete" }; xkb_symbols { include "pc+us+inet(evdev)" }; };\n')
# evdev codes, US layout
ROWS = {"1234567890-=": 2, "qwertyuiop[]": 16, "asdfghjkl;'": 30, "zxcvbnm,./": 44}
KEYS = {c: base + i for row, base in ROWS.items() for i, c in enumerate(row)}
KEYS.update({" ": 57, "\n": 28, "\t": 15, "`": 41, "\\": 43, "Return": 28, "Escape": 1, "Tab": 15, "BackSpace": 14, "space": 57,
             "F4": 62, "Delete": 111, "Up": 103, "Down": 108, "Left": 105, "Right": 106})
SHIFTED = dict(zip('!@#$%^&*()_+{}:"<>?~|', '1234567890-=[];\',./`\\'))
MODS = {"shift": (42, 1), "ctrl": (29, 4), "alt": (56, 8), "super": (125, 64)}   # evdev key, xkb modifier bit


def serve():
    top = tempfile.mkdtemp(); gen = os.path.join(top, "wlproto"); os.mkdir(gen)
    open(os.path.join(gen, "__init__.py"), "w").close()
    subprocess.run([sys.executable, "-m", "pywayland.scanner", "-i", "/usr/share/wayland/wayland.xml",
                    *[os.path.join(HERE, "protocols", f) for f in sorted(os.listdir(os.path.join(HERE, "protocols"))) if f.endswith(".xml")],
                    "-o", gen], check=True)   # its errors go to the log
    sys.path.insert(0, top)
    from pywayland.client import Display
    from pywayland.protocol.wayland import WlSeat
    from wlproto.wlr_virtual_pointer_unstable_v1 import ZwlrVirtualPointerManagerV1
    from wlproto.virtual_keyboard_unstable_v1 import ZwpVirtualKeyboardManagerV1

    g = {}
    d = Display(); d.connect()
    reg = d.get_registry()
    def on_global(r, name, iface, ver):
        cls = {"wl_seat": WlSeat, "zwlr_virtual_pointer_manager_v1": ZwlrVirtualPointerManagerV1,
               "zwp_virtual_keyboard_manager_v1": ZwpVirtualKeyboardManagerV1}.get(iface)
        if cls and iface not in g: g[iface] = r.bind(name, cls, min(ver, cls.version))
    reg.dispatcher["global"] = on_global
    d.roundtrip()
    seat = g["wl_seat"]
    ptr = g["zwlr_virtual_pointer_manager_v1"].create_virtual_pointer(seat)
    kbd = g["zwp_virtual_keyboard_manager_v1"].create_virtual_keyboard(seat)
    km = tempfile.TemporaryFile(); km.write(KEYMAP.encode()); km.flush()
    kbd.keymap(1, km.fileno(), len(KEYMAP.encode()))
    d.roundtrip()
    t = lambda: int(time.monotonic() * 1000) & 0xFFFFFFFF
    pos = [0, 0]
    def move(x, y):
        pos[:] = [x, y]; ptr.motion_absolute(t(), x, y, W, H); ptr.frame(); d.roundtrip(); time.sleep(0.03)
    def button(name, down):
        ptr.button(t(), BTN[name], 1 if down else 0); ptr.frame(); d.roundtrip(); time.sleep(0.05)
    def tap(code, mods=()):
        mask = sum(MODS[m][1] for m in mods)
        for m in mods: kbd.key(t(), MODS[m][0], 1)
        if mask: kbd.modifiers(mask, 0, 0, 0)   # clients take the modifier state from here
        kbd.key(t(), code, 1); d.roundtrip(); time.sleep(0.02)
        kbd.key(t(), code, 0)
        if mask: kbd.modifiers(0, 0, 0, 0)
        for m in reversed(mods): kbd.key(t(), MODS[m][0], 0)
        d.roundtrip(); time.sleep(0.02)
    def typ(s):
        for c in s:
            if c in SHIFTED: tap(KEYS[SHIFTED[c]], ["shift"])
            elif c.isupper() and c.lower() in KEYS: tap(KEYS[c.lower()], ["shift"])
            else: tap(KEYS[c])
    def run(cmd):
        a = cmd.split(" ")
        if a[0] == "move": move(int(a[1]), int(a[2]))
        elif a[0] == "click": button(a[1] if len(a) > 1 else "left", True); button(a[1] if len(a) > 1 else "left", False)
        elif a[0] == "drag":
            x1, y1, x2, y2 = map(int, a[1:5]); move(x1, y1); button("left", True)
            for i in range(1, 11): move(x1 + (x2 - x1) * i // 10, y1 + (y2 - y1) * i // 10)
            time.sleep(0.5); button("left", False)   # let the compositor catch up with the pointer
        elif a[0] == "type": typ(cmd[5:])
        elif a[0] == "key":
            *mods, k = a[1].split("+"); tap(KEYS[k] if k in KEYS else KEYS[k.lower()], mods)
        else: raise ValueError("unknown command: " + cmd)

    if os.path.exists(SOCK): os.unlink(SOCK)
    s = socket.socket(socket.AF_UNIX); s.bind(SOCK); os.chmod(SOCK, 0o666); s.listen(4)
    while True:
        c, _ = s.accept(); c.settimeout(5)
        try:
            run(c.makefile().readline().rstrip("\n")); c.sendall(b"ok\n")   # a client that left early only loses its reply
        except Exception as e:
            try: c.sendall(("error: %s\n" % e).encode())
            except OSError: pass
        c.close()


def send(cmd):
    c = socket.socket(socket.AF_UNIX); c.settimeout(30); c.connect(SOCK); c.sendall((cmd + "\n").encode())
    r = c.makefile().readline().strip(); print(r)
    sys.exit(0 if r == "ok" else 1)


if __name__ == "__main__":
    if sys.argv[1:2] == ["serve"]: serve()
    elif len(sys.argv) > 1: send(" ".join(sys.argv[1:]))
    else: sys.exit(__doc__)
