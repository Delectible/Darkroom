"""Film Lab checks: is every stock sane, and does it measure like film?
  python3 checks.py [--stocks a,b] [--quick]

1. Tone: grey wedge -7..+6 stops: monotonic, neutral, black and white points.
2. Colour: chart saturation vs the stock's target, hue shifts, greys.
3. Grain: display noise vs tone on flat fields; colour share of the grain.
4. Sharpness: slanted-edge MTF50 of the output, cycles/pixel.
5. Latitude: one photo from -3 to +4 stops (strip in out_checks/).
6. Robustness: no NaN, same seed -> same picture, timings.
7. Glass: each Colour filter glass moves the picture enough to see, not so
   far it is unusable, and differs from the other glasses.
"""
import argparse
import glob
import math
import os
import time
from dataclasses import replace

import cv2
import numpy as np
from PIL import Image

from fe2 import calib as C
from fe2 import engine as E
from fe2.stocks import STOCKS

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = f'{HERE}/out_checks'
STOPS = np.arange(-7, 6.5, 1.0)

# Display grain (sRGB 0..1 std at mid grey, after the scan) each stock aims for.
# Roughly what lab scans of the real stocks measure in an even mid-tone.
# Grain at grey as seen on a phone-sized lab scan: visible, but 200 and
# slower stocks only just (the owner: noticeable, yet 200s very subtle and
# the single-use camera lighter), and shadows about as grainy as mid-tones,
# like a real lab scan of consumer 400.
GRAIN = {'sunny100': 0.012, 'soft400': 0.019, 'summer200': 0.013, 'neon800t': 0.036, 'postcard50': 0.006,
         'noir400': 0.054, 'instant': 0.003, 'snapshot27': 0.023}


def still(st):
    """Same stock on a perfect camera (no vignette, glare or glow) for measuring."""
    cam = replace(st.camera, vignette=0.0, glare=0.0, glow=0.0, lateral_ca=0.0, distortion=0.0,
                  lens_f50_edge=st.camera.lens_f50)
    return replace(st, camera=cam)


def to8(lin):
    return (E.lin_to_srgb(np.asarray(lin, np.float32)) * 255).round().astype(np.uint8)


def tone(sid, st):
    g = (E.GREY * 2.0 ** STOPS)[:, None].repeat(3, 1).astype(np.float32)
    o = C.points(g, E.compile_stock(st))
    s = (E.lin_to_srgb(o) * 255)
    y = s.mean(1)
    mono = bool(np.all(np.diff(y) >= -0.01))
    cast = float(np.abs(s[:, 0] - s[:, 2]).max())
    mid = s[7]
    print(f'  tone     black {y[0]:5.1f}  -3 {y[4]:5.1f}  grey {y[7]:5.1f}  +3 {y[10]:5.1f}  white {y[-1]:5.1f}'
          f'  monotonic {"yes" if mono else "NO"}  max R-B {cast:4.1f}  grey RGB {mid.round().astype(int)}')
    ok = mono and 100 <= y[7] <= 135 and y[0] < 60 and y[-1] > 235
    return ok


def colour(sid, st):
    st = E.compile_stock(st)
    if st.type == 'mono':
        return True
    out = C.points(C.CHART_LIN, st)
    a, b = C.oklab(E.srgb_to_lin(C.CHART)), C.oklab(out)
    ca, cb = np.hypot(a[:, 1], a[:, 2]), np.hypot(b[:, 1], b[:, 2])
    dh = (np.degrees(np.arctan2(b[:, 2], b[:, 1]) - np.arctan2(a[:, 2], a[:, 1])) + 180) % 360 - 180
    ratio = C.chroma_ratio(st, out)
    hs = C.hue_shift(st)
    names = list(C.NAMES[:18]) + list(C.EXTRA_NAMES)
    want = np.array([(st.hues or {}).get(n, 0) for n in names])
    off = hs - want
    worst = np.argsort(-np.abs(dh[:18]))[:3]
    greys = np.hypot(b[18:, 1], b[18:, 2]).max()
    print(f'  colour   saturation {ratio:.2f} (target {st.saturation})  interimage {st.interimage:+.2f}'
          f'  skin {cb[1] / ca[1]:.2f}x {dh[1]:+.0f}deg  sky {cb[2] / ca[2]:.2f}x {dh[2]:+.0f}deg'
          f'  biggest hue moves: ' + ', '.join(f'{C.NAMES[i]} {dh[i]:+.0f}' for i in worst) +
          f'  grey tint {greys:.3f}')
    sat = '  '.join(f'{n} {hs[names.index(n)]:+.0f}deg' for n in ('clear sky', 'lantern', 'red light'))
    print(f'           {sat}  hue error vs the stock\'s targets: rms {np.sqrt((off ** 2).mean()):.1f}'
          f' max {np.abs(off).max():.0f}deg ({names[int(np.argmax(np.abs(off)))]})')
    # Memory colours (skin, sky, foliage, lights) must hold tightly; other
    # chart colours may drift a little more (slides' steep curves move hues on
    # their own), and the chart's cyan, outside most films' gamut, goes toward
    # blue on vivid stocks as real film does.
    neg = st.type in ('negative', 'mono')
    memory = ('light skin', 'dark skin', 'blue sky', 'foliage', 'clear sky', 'bright foliage', 'lantern',
              'red light')
    # A stock with a deliberate colour cast (Summer's gold) moves pale colours
    # a little more on top.
    other = (15 if neg else 25) + (5 if greys > 0.02 else 0)
    lim = np.array([(10 if neg else 15) if n in memory else (30 if neg else 35) if n == 'cyan'
                    else other for n in names])
    bad = [f'{n} {o:+.0f}' for n, o, l in zip(names, off, lim) if abs(o) >= l]
    if bad:
        print('           over the limit: ' + ', '.join(bad))
    return abs(ratio - (st.saturation or ratio)) < 0.03 and not bad


def grain(sid, st, size=700):
    """sRGB noise on flat grey fields from -3 to +3 stops (camera source)."""
    st = still(st)
    res = []
    for k in (-3, -2, -1, 0, 1, 2, 3):
        v = E.GREY * 2.0 ** k
        img = np.full((size, size, 3), to8(v), np.uint8)
        # Expose the frame "correctly" so the patch sits k stops from grey.
        out, _ = E.render(img, st, E.Shot(ev=12, source='camera'), seed=3)
        f = out[100:-100, 100:-100].astype(np.float32) / 255
        hp = f - np.stack([E.blur(f[..., c], 25) for c in range(3)], -1)
        y = hp @ E.REC709
        chroma = (hp - y[..., None]).std()
        res.append((k, float(f.mean()), float(y.std()), float(chroma / max(y.std(), 1e-6))))
    mid = [r for r in res if r[0] == 0][0]
    target = GRAIN.get(sid)
    print('  grain    ' + '  '.join(f'{k:+d}:{s * 1000:4.1f}' for k, _, s, _ in res) +
          f'  (x1000 sRGB; target at grey {target * 1000 if target else 0:.0f})  colour share {mid[3]:.2f}')
    return target is None or abs(mid[2] / target - 1) < 0.25, res


def mtf50(sid, st):
    """Slanted edge (5 deg), grain off: MTF50 of the output in cycles/pixel.
    The edge is drawn at the scan size, so render() does no resizing."""
    st = replace(still(st), rms=0.0, mottle=0.0)
    h = w = st.scan_px
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ang = math.radians(5)
    dist = (xx - w / 2) * math.cos(ang) + (yy - h / 2) * math.sin(ang)
    # Antialiased edge (pixel coverage), mid-tones so the curve stays near linear.
    cover = np.clip(dist + 0.5, 0, 1)
    lin = np.repeat((0.09 + 0.18 * cover).astype(np.float32)[..., None], 3, 2)
    big = to8(lin)
    out, _ = E.render(big, st, E.Shot(ev=12, source='camera'), seed=1)
    y = E.srgb_to_lin(out.astype(np.float32) / 255) @ E.REC709
    H, W = y.shape
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    d = (xx - W / 2) * math.cos(ang) + (yy - H / 2) * math.sin(ang)
    m = (np.abs(d) < 24) & (yy > H * 0.25) & (yy < H * 0.75)
    bins = np.round(d[m] * 4).astype(int)
    lo = bins.min()
    esf = np.bincount(bins - lo, y[m]) / np.maximum(np.bincount(bins - lo), 1)
    lsf = np.diff(esf) * np.hamming(len(esf) - 1)
    spec = np.abs(np.fft.rfft(lsf, 4096))
    spec /= spec[0]
    f = np.fft.rfftfreq(4096, 0.25)
    i = int(np.argmax(spec < 0.5))
    f50 = float(np.interp(0.5, [spec[i], spec[i - 1]], [f[i], f[i - 1]]))
    print(f'  sharp    MTF50 {f50:.3f} cy/px at {st.scan_px} px short side  (lab scans ~0.20-0.30; phone ~0.4-0.5)')
    return 0.18 <= f50 <= 0.34


def latitude(sid, st, key='16'):
    """One photo from 3 under to 4 over (camera bias), side by side."""
    path = glob.glob(f'{HERE}/samples/{key}_*')
    if not path:
        return True
    src = np.asarray(Image.open(path[0]).convert('RGB'))
    src = np.asarray(Image.fromarray(src).resize((600, round(600 * src.shape[0] / src.shape[1])), Image.LANCZOS))
    tiles, means = [], []
    for k in (-3, -2, -1, 0, 1, 2, 3, 4):
        s2 = replace(st, scan_px=400, camera=replace(st.camera, bias=k, mode='fixed', aperture=4.0,
                                                    slowest=1 / 250))
        shot = E.Shot(ev=math.log2(16 * 250) - math.log2(st.iso / 100), source='camera')
        out, rep = E.render(src, s2, shot, seed=2)
        tiles.append(out)
        means.append(out.mean())
    os.makedirs(OUT, exist_ok=True)
    hh = min(t.shape[0] for t in tiles)
    Image.fromarray(np.concatenate([t[:hh] for t in tiles], 1)).save(f'{OUT}/latitude_{sid}.jpg', quality=88)
    print('  latitude ' + '  '.join(f'{k:+d}:{m:5.1f}' for k, m in zip(range(-3, 5), means)) +
          f'  (mean sRGB; strip in out_checks/latitude_{sid}.jpg)')
    lo, hi = (40, 200) if st.type in ('negative', 'mono') else (25, 235)   # positives have little latitude
    return all(lo < m < hi for m in means)


def robust(sid, st):
    src = np.asarray(Image.open(glob.glob(f'{HERE}/samples/12_*')[0]).convert('RGB'))[:600, :800]
    a, ra = E.render(src, st, E.Shot(ev=15), seed=5)
    b, _ = E.render(src, st, E.Shot(ev=15), seed=5)
    c, _ = E.render(src, st, E.Shot(ev=15), seed=6)
    same, differs = np.array_equal(a, b), not np.array_equal(a, c)
    big = np.asarray(Image.open(glob.glob(f'{HERE}/samples/12_*')[0]).convert('RGB'))
    t = time.perf_counter()
    _, rep = E.render(big, st, E.Shot(ev=15), seed=5)
    total = time.perf_counter() - t
    print(f'  robust   deterministic {"yes" if same else "NO"}  seed changes grain {"yes" if differs else "NO"}'
          f'  full frame {total:.1f}s  ' + ' '.join(f'{k} {v}' for k, v in rep.times.items()))
    return same and differs


GLASS_DE = (5.0, 26.0)     # mean colour change (CIE76 on a blurred copy): seen, not wild
GLASS_APART = 4.0          # least difference between two glasses on the same stock
# Black and white: only lightness and the toner move, so the bar is lower,
# but every glass must still look different (filter, grade, toner, effect).
GLASS_DE_MONO, GLASS_APART_MONO = (4.0, 26.0), 4.0


def glass(sid, st, keys=('04', '12', '15', '18')):
    """Each glass against none, on a few small photos."""
    from fe2.glass import GLASSES
    small = replace(st, scan_px=420)
    labs = {}
    for g in [None, *GLASSES]:
        frames = []
        for key in keys:
            path = glob.glob(f'{HERE}/samples/{key}_*')[0]
            src = np.asarray(Image.open(path).convert('RGB').resize((630, 420), Image.LANCZOS))
            meta = SCENES[key]
            out, _ = E.render(src, small, E.Shot(ev=meta['ev'], light=meta['light'], source=meta['source'],
                                                 glass=g), seed=3)
            f = cv2.GaussianBlur(out.astype(np.float32) / 255, (0, 0), 3)
            frames.append(cv2.cvtColor(f, cv2.COLOR_RGB2Lab))
        labs[g] = np.stack(frames)
    de = {g: float(np.linalg.norm(labs[g] - labs[None], axis=-1).mean()) for g in GLASSES}
    names = list(GLASSES)
    apart = min(float(np.linalg.norm(labs[a] - labs[b], axis=-1).mean())
                for i, a in enumerate(names) for b in names[i + 1:])
    lo, hi = GLASS_DE_MONO if st.type == 'mono' else GLASS_DE
    need = GLASS_APART_MONO if st.type == 'mono' else GLASS_APART
    print('  glass    ' + '  '.join(f'{g} {v:4.1f}' for g, v in de.items()) +
          f'  (mean dE vs none; aim {lo:g}-{hi:g})  closest pair {apart:.1f} (aim {need:g}+)')
    return all(lo <= v <= hi for v in de.values()) and apart >= need


SCENES = {k: v for k, v in __import__('json').load(open(f'{HERE}/scenes.json')).items() if k[0] != '_'}


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--stocks', default=','.join(STOCKS))
    ap.add_argument('--quick', action='store_true', help='tone and colour only')
    ap.add_argument('--glass', action='store_true', help='the glass check only')
    a = ap.parse_args()
    fails = []
    for sid in a.stocks.split(','):
        st = STOCKS[sid]
        print(f'{sid} ({st.name}, {st.type}, ISO {st.iso:g})')
        if a.glass:
            fails += [f'{sid} glass'] if not glass(sid, st) else []
            continue
        checks = [('tone', tone(sid, st)), ('colour', colour(sid, st))]
        if not a.quick:
            g, _ = grain(sid, st)
            checks += [('grain', g), ('sharpness', mtf50(sid, st)), ('latitude', latitude(sid, st)),
                       ('robustness', robust(sid, st)), ('glass', glass(sid, st))]
        fails += [f'{sid} {n}' for n, ok in checks if not ok]
    print('\nall checks pass' if not fails else '\nneeds a look: ' + ', '.join(fails))
