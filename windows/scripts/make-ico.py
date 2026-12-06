#!/usr/bin/env python3
"""Generate multi-resolution Windows .ico files from repo root icon.png."""
import os
import sys
from pathlib import Path
from PIL import Image

def main():
    repo_root = Path(__file__).resolve().parents[2]
    src_png = repo_root / "icon.png"
    if not src_png.exists():
        sys.exit(f"Missing {src_png}")

    img = Image.open(src_png).convert("RGBA")
    sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]

    targets = [
        repo_root / "windows" / "assets" / "trifecta.ico",
        repo_root / "windows" / "weasel" / "resource" / "weasel.ico",
    ]
    for dst in targets:
        dst.parent.mkdir(parents=True, exist_ok=True)
        img.save(dst, format="ICO", sizes=sizes)
        print(f"[OK] Generated {dst} ({dst.stat().st_size} bytes)")

if __name__ == "__main__":
    main()
