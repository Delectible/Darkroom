"""Film Engine 2 stock pack: every stock compiled (the colour fit, slide
curves, paper toes) and every glass's tables, written for the app.

  python3 bake.py            # writes assets/film_engine/fe2.json
  python3 bake.py --fixtures # also the parity fixtures for test/fe2_*

The app reads only this file (lib/core/processing/fe2/fe2_stock.dart); a
contract test checks it was baked from the current lab (stock hash).
"""
import argparse
import hashlib
import json
import math
import os
from dataclasses import asdict, fields

import numpy as np

from fe2 import engine as E
from fe2 import glass as G
from fe2 import ops
from fe2.stocks import STOCKS

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(f'{HERE}/../..')
OUT = f'{ROOT}/assets/film_engine/fe2.json'


def num(v):
    if isinstance(v, (list, tuple, np.ndarray)):
        return [num(x) for x in v]
    if isinstance(v, (bool, str)) or v is None:
        return v
    return round(float(v), 9)


def paper_t0(st, c):
    """The paper toe position paper() solves (same grid and interpolation)."""
    g = st.paper_gamma[c]
    span = (st.paper_dmax - st.paper_dmin) / g
    target = -math.log10(st.print_grey)
    wt, ws = st.paper_toe, st.paper_shoulder
    xs = np.linspace(-3, 3, 6001, dtype=np.float32)
    rr = (wt * E.softplus(xs / wt) - ws * E.softplus((xs - span) / ws)) * g
    return -float(np.interp(target, rr, xs))


def camera(cam):
    return {f.name: num(getattr(cam, f.name)) for f in fields(cam)}


SKIP = {'camera', 'saturation', 'hues', 'name'}


def stock(sid, st0):
    st = E.compile_stock(st0)
    d = {'id': sid, 'name': st.name}
    for f in fields(st):
        if f.name in SKIP:
            continue
        d[f.name] = num(getattr(st, f.name))
    d['camera'] = camera(st.camera)
    n = 1 if st.type == 'mono' else 3
    d['paper_t0'] = [paper_t0(st, c) for c in range(n)]
    glasses = {}
    mono = st.type == 'mono'
    for gid, g in G.GLASSES.items():
        scale = G.DENSITY * (g.mono_strength if mono else g.strength * G.TYPE_SCALE.get(st.type, 1.0))
        mid = G.logs(g, 0.0, scale, mono)
        rim = G.logs(g, g.shift, scale * G.EDGE_DENSITY, mono)
        tint = np.exp(mid[0:3])
        e = {'mid': num(mid), 'rim': num(rim), 'glow_tint': num(tint / tint.max()),
             'vivid': 0.0 if mono else g.vivid, 'mono_ir': g.mono_ir if mono else 0.0,
             'mono_glow': g.mono_glow if mono else 0.0}
        if mono:
            graded = E.compile_stock(G.grade(st0, gid))
            e['paper_gamma'] = num(graded.paper_gamma)
            e['paper_t0'] = [paper_t0(graded, 0)]
            e['tone'] = num(g.tone)
        glasses[gid] = e
    d['glass'] = glasses
    return d


def bake():
    pack = {
        'version': 1,
        'grey': E.GREY,
        'rec709': num(E.REC709),
        'lights': {k: list(v) for k, v in E.LIGHTS.items()},
        'proxy': E.PROXY,
        'tile': ops.TILE,
        'glass': {'edge_from': G.EDGE_FROM, 'glow': G.GLOW, 'glow_from': G.GLOW_FROM, 'glow_size': G.GLOW_SIZE},
        'stocks': {sid: stock(sid, st) for sid, st in STOCKS.items()},
    }
    src = ''.join(open(f'{HERE}/fe2/{f}').read() for f in ('engine.py', 'glass.py', 'stocks.py', 'calib.py', 'ops.py'))
    pack['source'] = hashlib.sha256(src.encode()).hexdigest()[:16]
    return pack


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--fixtures', action='store_true')
    a = ap.parse_args()
    pack = bake()
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, 'w') as f:
        json.dump(pack, f, indent=1, sort_keys=True)
        f.write('\n')
    print('wrote', OUT, os.path.getsize(OUT), 'bytes, source', pack['source'])
    if a.fixtures:
        import fixtures
        fixtures.write()
