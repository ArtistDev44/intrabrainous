#!/usr/bin/env python3
"""Ecrit tous les plans en SVG puis en PNG dans ../plans_2d. Usage : python3 rendu.py [dossier] [nom...]"""
import glob, os, subprocess, sys
from concurrent.futures import ProcessPoolExecutor
import plans, surface

ICI = os.path.dirname(os.path.abspath(__file__))
S_ = surface.surface
# nom, fabrique, argument, echelle du PNG
JOBS = [("0_surface_complete", S_, None, 2)] + [(f"0{'abcdef'[i]}_surface_{n}", S_, n, 3) for i, (n, _) in enumerate(surface.SECT)] + \
       [("1_defense_controle", plans.niveau1, 0, 3), ("2_technique", plans.niveau2, 0, 3), ("3_refuge", plans.niveau3, 0, 3)]


def one(j):
    n, f, a, k, dst = j; p = f() if a in (None, 0) else f(a); t = p.svg(); svg, png = (os.path.join(dst, f"plan_{n}.{e}") for e in ("svg", "png"))
    open(svg, "w").write(t); w, h = p.win[2] * plans.T, p.win[3] * plans.T
    chrome = sorted(glob.glob(os.path.expanduser("~/.cache/ms-playwright/chromium_headless_shell-*/*/*headless*shell*")))[-1]
    if os.path.exists(png): os.remove(png)
    r = subprocess.run([chrome, "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars", f"--force-device-scale-factor={k}", f"--window-size={w},{h}", f"--screenshot={png}", "file://" + svg], capture_output=True, text=True, timeout=280)
    return f"{n} : svg {len(t) // 1024} Ko, png {os.path.getsize(png) // 1024 if os.path.exists(png) else 'ABSENT ' + r.stderr[-300:]} Ko"


if __name__ == "__main__":
    dst = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ICI, "..", "plans_2d")); os.makedirs(dst, exist_ok=True); pick = sys.argv[2:]
    with ProcessPoolExecutor(4) as ex:
        for r in ex.map(one, [(*j, dst) for j in JOBS if not pick or any(q in j[0] for q in pick)]): print(r, flush=True)
