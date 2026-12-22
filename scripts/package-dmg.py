#!/usr/bin/env python3
"""Package an existing universal BiliSwift.app without rebuilding or re-signing it."""

import argparse
import hashlib
import plistlib
import subprocess
import tempfile
from pathlib import Path

from dmgbuild import build_dmg


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Path to the signed .app bundle")
    app = parser.parse_args().app.resolve()
    contents = app / "Contents"
    with (contents / "Info.plist").open("rb") as file:
        info = plistlib.load(file)
    if info["CFBundleExecutable"] != "BiliSwift":
        parser.error("Expected a BiliSwift application bundle")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    archs = subprocess.check_output(["lipo", "-archs", contents / "MacOS/BiliSwift"], text=True)
    if not {"arm64", "x86_64"}.issubset(archs.split()):
        parser.error("Expected a universal build with both arm64 and x86_64")

    dist = Path(__file__).resolve().parents[1] / "dist"
    dist.mkdir(exist_ok=True)
    name = f"BiliSwift-{info['CFBundleShortVersionString']}-macOS-universal.dmg"
    with tempfile.TemporaryDirectory(dir=dist) as temp:
        image = Path(temp) / name
        background = Path(temp) / "background.png"
        subprocess.run(
            ["swift", Path(__file__).with_name("dmg-background.swift"), background],
            check=True,
        )
        build_dmg(str(image), "哔哩助理", settings={
            "format": "UDZO",
            "files": [(str(app), "BiliSwift.app")],
            "symlinks": {"Applications": "/Applications"},
            "icon": str(contents / "Resources/AppIcon.icns"),
            # Finder can keep the user's path and status bars visible.
            "window_rect": ((180, 160), (600, 400)),
            "icon_locations": {"BiliSwift.app": (150, 190), "Applications": (450, 190)},
            "icon_size": 112,
            "text_size": 14,
            "background": str(background),
        })
        subprocess.run(["hdiutil", "verify", "-quiet", image], check=True)
        with image.open("rb") as file:
            digest = hashlib.file_digest(file, "sha256").hexdigest()
        checksum = Path(temp) / (name + ".sha256")
        checksum.write_text(f"{digest}  {name}\n", encoding="utf-8")
        image.replace(dist / name)
        checksum.replace(dist / checksum.name)
    print(f"{dist / name}\n{dist / checksum.name}")


if __name__ == "__main__":
    main()
