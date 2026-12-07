#!/usr/bin/env python3
"""Shrinks the web download by changing how Godot IMPORTS images (the source
files in assets/ are never touched). Run from the poker_godot folder:

    python3 tools/shrink_imports.py          # apply
    python3 tools/shrink_imports.py --undo   # back to lossless / full size
    Godot --headless --path . --import       # then re-import

What it changes:
  paintings/   lossy (WebP) + at most 1024 px
  hdri/        at most 1024 px (they are only blurry backdrops)
  *_diff*      colour maps of textures and models: lossy (WebP)
  models/      every texture at most 512 px (props are small on screen)
Normal / roughness maps and the characters are left alone.
"""
import os, re, sys

UNDO = "--undo" in sys.argv
changed = 0

def edit(path, mode=None, limit=None):
    global changed
    t = open(path).read()
    o = t
    if mode is not None:
        t = re.sub(r"compress/mode=\d+", "compress/mode=%d" % (0 if UNDO else mode), t)
    if limit is not None:
        t = re.sub(r"process/size_limit=\d+", "process/size_limit=%d" % (0 if UNDO else limit), t)
    if t != o:
        open(path, "w").write(t)
        changed += 1

for dp, _, fs in os.walk("assets"):
    for f in fs:
        if not f.endswith(".import"):
            continue
        p = os.path.join(dp, f)
        if 'importer="texture"' not in open(p).read():
            continue
        top = dp.split(os.sep)[1] if os.sep in dp else ""
        if top == "paintings":
            edit(p, mode=1, limit=1024)
        elif top == "hdri":
            edit(p, limit=1024)
        elif top == "models":
            edit(p, mode=1 if "_diff" in f else None, limit=512)
        elif top == "textures" and "_diff" in f:
            edit(p, mode=1)
print(("undid" if UNDO else "changed"), changed, "import files")
