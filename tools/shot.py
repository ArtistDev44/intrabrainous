#!/usr/bin/env python3
"""Screenshot helper for in-game testing (DISPLAY=:1). Usage: shot.py <outfile>"""
import os, sys
os.environ.setdefault('DISPLAY', ':1')
from PIL import ImageGrab
out = sys.argv[1] if len(sys.argv) > 1 else '/tmp/shot.png'
ImageGrab.grab().save(out)
print(out)
