#!/usr/bin/env python3
"""A screenshot of the phone with what its glass hides marked red.

    dev/phone-screen.py OUT.png

A screenshot is the full rectangle; the rounded corners and camera cutout come from Android's
own report (`adb shell dumpsys display`). Needs adb and python3-pil, and the Terminal app in
front (nothing else is captured). --screenshot and --dumpsys read saved copies instead.
"""
import argparse
import io
import re
import subprocess
import sys

from PIL import Image, ImageDraw

RED = (200, 0, 0)


def adb(*args):
    return subprocess.run(["adb", *args], check=True, capture_output=True, timeout=60).stdout


def hidden(dumpsys, size):
    """The hidden areas as a mask (255 = hidden) for a screenshot of this size."""
    device = next(l for l in dumpsys.splitlines() if "DisplayDeviceInfo{" in l)
    rotation = int(re.search(r"mOverrideDisplayInfo=.*?\brotation (\d)", dumpsys).group(1))
    # Android reports these for the phone held upright; the screenshot is as it is held now.
    natural = size if rotation in (0, 2) else size[::-1]
    mask = Image.new("L", natural, 0)
    draw = ImageDraw.Draw(mask)
    w, h = natural
    corners = re.findall(r"position=(\w+), radius=(\d+)", device)
    for position, radius in corners:
        r = int(radius)
        if r == 0:
            continue
        x = 0 if position.endswith("Left") else w - r
        y = 0 if position.startswith("Top") else h - r
        square = Image.new("L", (r, r), 255)
        cx = r if position.endswith("Left") else 0
        cy = r if position.startswith("Top") else 0
        ImageDraw.Draw(square).ellipse([cx - r, cy - r, cx + r - 1, cy + r - 1], fill=0)
        mask.paste(square, (x, y))
    # The camera itself, where the cutout is described as a circle against the left edge
    # (Pixels do); otherwise the whole rectangle Android keeps clear for it.
    circle = re.search(r"cutoutSpec=\{m ([\d.]+),([\d.]+) a ([\d.]+),\3 [^}]*@left", device)
    physical = re.search(r"physicalDisplayWidth=(\d+)", device)
    if circle and physical:
        scale = w / int(physical.group(1))
        x, y, r = (float(v) * scale for v in circle.groups())
        draw.ellipse([x - 2 * r, y - r, x, y + r], fill=255)
    else:
        bounds = re.search(r"boundingRect=\{Bounds=\[(.*?)\]", device)
        for box in re.findall(r"Rect\((\d+), (\d+) - (\d+), (\d+)\)", bounds.group(1) if bounds else ""):
            x0, y0, x1, y1 = map(int, box)
            if x1 > x0 and y1 > y0:
                draw.rectangle([x0, y0, x1 - 1, y1 - 1], fill=255)
    # rotation 1: the phone's top is on the left; 3: on the right.
    return mask.rotate(90 * rotation, expand=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("out")
    parser.add_argument("--screenshot")
    parser.add_argument("--dumpsys")
    args = parser.parse_args()
    if args.screenshot:
        shot = Image.open(args.screenshot)
    else:
        front = [l for l in adb("shell", "dumpsys", "window").decode().splitlines() if "mCurrentFocus" in l]
        if not any("virtualization.terminal" in l for l in front):
            sys.exit("the Terminal app is not in front -- open it first")
        shot = Image.open(io.BytesIO(adb("exec-out", "screencap", "-p")))
    if args.dumpsys:
        with open(args.dumpsys) as f:
            dumpsys = f.read()
    else:
        dumpsys = adb("shell", "dumpsys", "display").decode()
    shot = shot.convert("RGB")
    Image.composite(Image.new("RGB", shot.size, RED), shot, hidden(dumpsys, shot.size)).save(args.out)


if __name__ == "__main__":
    main()
