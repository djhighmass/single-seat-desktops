#!/usr/bin/env python3
"""probe.py [--title T] [--width W] [--height H] -- a test window of one solid colour (#ff00ff).

Why not a real application: labwc has no way to ask where a window is, and an
application's own title bar or size varies. This window asks for the compositor's
title bar (xdg-decoration) and fills everything else with one colour, so a
screenshot shows exactly where its content is. It runs until its window is closed.
"""
import argparse, mmap, os, subprocess, sys, tempfile

ap = argparse.ArgumentParser()
ap.add_argument("--title", default="Probe")
ap.add_argument("--width", type=int, default=300)
ap.add_argument("--height", type=int, default=150)
args = ap.parse_args()
PROTO = "/usr/share/wayland-protocols"
COLOR = 0xFFFF00FF   # XRGB8888: magenta

top = tempfile.mkdtemp(); gen = os.path.join(top, "wlproto"); os.mkdir(gen)
open(os.path.join(gen, "__init__.py"), "w").close()
subprocess.run([sys.executable, "-m", "pywayland.scanner", "-i", "/usr/share/wayland/wayland.xml",
                f"{PROTO}/stable/xdg-shell/xdg-shell.xml",
                f"{PROTO}/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml", "-o", gen], check=True)
sys.path.insert(0, top)
from pywayland.client import Display
from pywayland.protocol.wayland import WlCompositor, WlShm
from wlproto.xdg_shell import XdgWmBase
from wlproto.xdg_decoration_unstable_v1 import ZxdgDecorationManagerV1

g = {}
d = Display(); d.connect()
reg = d.get_registry()
def on_global(r, name, iface, ver):
    cls = {"wl_compositor": WlCompositor, "wl_shm": WlShm, "xdg_wm_base": XdgWmBase,
           "zxdg_decoration_manager_v1": ZxdgDecorationManagerV1}.get(iface)
    if cls and iface not in g: g[iface] = r.bind(name, cls, min(ver, cls.version))
reg.dispatcher["global"] = on_global
d.roundtrip()
g["xdg_wm_base"].dispatcher["ping"] = lambda wm, serial: wm.pong(serial)

surface = g["wl_compositor"].create_surface()
xsurf = g["xdg_wm_base"].get_xdg_surface(surface)
top_ = xsurf.get_toplevel()
top_.set_title(args.title); top_.set_app_id(args.title)
if "zxdg_decoration_manager_v1" in g:
    g["zxdg_decoration_manager_v1"].get_toplevel_decoration(top_).set_mode(2)   # server side
size = [args.width, args.height]
buffers = []
running = [True]

def paint():
    w, h = size
    stride = w * 4
    fd = os.memfd_create("probe"); os.ftruncate(fd, stride * h)
    with mmap.mmap(fd, stride * h) as m:
        m.write(COLOR.to_bytes(4, "little") * (w * h))
    pool = g["wl_shm"].create_pool(fd, stride * h)
    buf = pool.create_buffer(0, w, h, stride, WlShm.format.xrgb8888)
    pool.destroy(); os.close(fd)
    buffers.append(buf)
    surface.attach(buf, 0, 0); surface.damage(0, 0, w, h); surface.commit()

def on_toplevel_configure(t, w, h, states):
    if w > 0 and h > 0: size[:] = [w, h]
top_.dispatcher["configure"] = on_toplevel_configure
top_.dispatcher["close"] = lambda t: running.__setitem__(0, False)
def on_xdg_configure(x, serial):
    x.ack_configure(serial); paint()
xsurf.dispatcher["configure"] = on_xdg_configure
surface.commit()
while running[0]:
    d.flush()
    if d.dispatch(block=True) == -1: break
