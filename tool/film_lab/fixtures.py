"""Parity fixtures for the app's Film Engine 2 (test/fe2_parity_test.dart):
synthetic scenes (no photos: the repo is public) rendered by the lab, with
the shot, the meter and the picture, so the Dart CPU engine (and through it
the GPU) can be held to the lab pixel for pixel.

  python3 bake.py --fixtures
"""
import json
import os
from dataclasses import replace

import numpy as np
from PIL import Image

from fe2 import engine as E
from fe2.stocks import STOCKS

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(f'{HERE}/../../test/fixtures/fe2')

# (name, stock, shot, width, height, proxy)
CASES = [
    ('sunny_day', 'sunny100', dict(ev=13.0), 240, 180, 60),
    ('soft_shade_lilac', 'soft400', dict(ev=12.0, light='shade', glass='lilac'), 240, 180, 60),
    ('summer_tungsten_honey', 'summer200', dict(ev=8.0, light='tungsten', glass='honey'), 240, 180, 60),
    ('neon_flash', 'neon800t', dict(ev=7.0, light='tungsten', flash=True), 240, 180, 60),
    ('postcard_sunset', 'postcard50', dict(ev=14.0, glass='sunset', source='camera'), 240, 180, 60),
    ('noir_rose', 'noir400', dict(ev=12.0, glass='rose'), 180, 240, 60),
    ('noir_lagoon', 'noir400', dict(ev=13.0, glass='lagoon'), 240, 180, 60),
    ('instant_day', 'instant', dict(ev=11.0), 200, 200, 50),
    ('snapshot_rose', 'snapshot27', dict(ev=15.0, glass='rose'), 240, 180, 60),
    ('sunny_big_honey', 'sunny100', dict(ev=12.0, glass='honey', light='overcast'), 640, 480, 120),
]


def scene(w, h, k):
    """A test picture: sky gradient, a sun that clips, foliage, skin, the
    chart's colours, hard edges and a dark corner."""
    from fe2.calib import CHART
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    u, v = xx / (w - 1), yy / (h - 1)
    img = np.zeros((h, w, 3), np.float32)
    img[...] = np.stack([0.35 + 0.2 * u, 0.55 + 0.15 * u, 0.85 - 0.1 * v], -1)       # sky
    ground = v > 0.55
    img[ground] = np.stack([0.25 + 0.2 * u, 0.45 + 0.1 * np.sin(9 * u + k), 0.15 + 0.05 * v], -1)[ground]
    sun = ((xx - w * 0.78) ** 2 + (yy - h * 0.2) ** 2) < (0.07 * min(w, h)) ** 2
    img[sun] = 1.0
    for i, c in enumerate(CHART):
        cx, cy = int((0.05 + 0.15 * (i % 6)) * w), int((0.6 + 0.09 * (i // 6)) * h)
        img[cy:cy + max(2, h // 14), cx:cx + max(2, w // 10)] = c
    skin = ((xx - w * 0.3) ** 2 / (0.08 * w) ** 2 + (yy - h * 0.3) ** 2 / (0.12 * h) ** 2) < 1
    img[skin] = (0.86, 0.66, 0.55)
    img[(xx < w * 0.12) & (yy > h * 0.9)] = 0.02
    img[(xx > w * 0.45) & (xx < w * 0.47)] *= 0.3                                    # a post
    img += 0.015 * np.sin(xx * 1.7 + yy * 0.9 + k)[..., None]                       # texture
    return (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)


def write():
    os.makedirs(OUT, exist_ok=True)
    manifest = []
    for i, (name, sid, shot, w, h, proxy) in enumerate(CASES):
        src = scene(w, h, i)
        st = replace(STOCKS[sid], scan_px=min(w, h))
        seed = 1000 + i
        out, rep = E.render(src, st, E.Shot(**shot), seed=seed, proxy=proxy)
        Image.fromarray(src).save(f'{OUT}/{name}_in.png', optimize=True)
        Image.fromarray(out).save(f'{OUT}/{name}_out.png', optimize=True)
        m = rep.meter
        manifest.append({
            'name': name, 'stock': sid, 'seed': seed, 'proxy': proxy,
            'shot': {'ev': shot.get('ev'), 'light': shot.get('light', 'day'),
                     'phone': shot.get('source', 'phone') == 'phone', 'glass': shot.get('glass'),
                     'flash': shot.get('flash', False)},
            'meter': {'ref': m.get('ref', 0.0), 'mean': [float(v) for v in m['mean']], 'white': m.get('white', 0.0)},
            'exposure': rep.exposure,
        })
    with open(f'{OUT}/manifest.json', 'w') as f:
        json.dump(manifest, f, indent=1)
    size = sum(os.path.getsize(f'{OUT}/{p}') for p in os.listdir(OUT))
    print('fixtures', len(CASES), size, 'bytes')


if __name__ == '__main__':
    write()
