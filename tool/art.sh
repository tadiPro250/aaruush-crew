#!/bin/sh
# Rebuilds the launcher icons, launch images and notification icons. PYTHON must have Pillow.
cd "$(dirname "$0")/.." && flutter test test/art.dart && "${PYTHON:-python3}" -I tool/art.py
