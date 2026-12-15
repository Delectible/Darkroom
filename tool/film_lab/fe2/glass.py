"""The Colour filter lens's five glasses, in front of the film.

The same glasses as the app (lib/core/processing/filter_glass.dart: the
same transmission curves, layer sensitivities and seven-spectra split), but
here the glass filters the scene light before the film sees it, instead of
tinting the finished picture. So everything after it reacts: the meter
(auto cameras open up, the fixed single-use camera just gets less light),
halation (it follows the red that gets through), each stock's layers,
crosstalk and interimage, and the lab, which prints out part of the cast
on negatives. Slides and instant film have no lab: the glass stays, a
little lighter so it is still pleasant. On black and white film the glasses
are contrast filters (amber darkens blue skies, teal darkens skin and red).
"""
from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Callable

import numpy as np


def _sig(x):
    return 1 / (1 + math.exp(-x))


def _gau(x, c, w):
    return math.exp(-0.5 * ((x - c) / w) ** 2)


def _clamp(v):
    return min(max(v, 0.0), 1.0)


@dataclass(frozen=True)
class Glass:
    name: str
    transmission: Callable[[float], float]   # light of nm (400-700) let through, 0-1
    strength: float = 1.0
    shift: float = 0.0                        # nm the colour moves by at the corners


GLASSES = {
    'honey': Glass('Honey', lambda nm: 0.17 + 0.83 * _clamp((nm - 400) / 300) ** 2.1, shift=-18),
    'sunset': Glass('Sunset', lambda nm: _clamp(0.22 + 0.78 * _sig((nm - 568) / 16) + 0.22 * _gau(nm, 425, 22)),
                    shift=-26),
    'rose': Glass('Rose', lambda nm: 1 - 0.55 * _gau(nm, 545, 36), strength=1.1, shift=-30),
    'lilac': Glass('Lilac', lambda nm: _clamp(1 - 0.72 * _gau(nm, 570, 42) - 0.15 * _sig((nm - 650) / 12)),
                   strength=0.9, shift=30),
    'lagoon': Glass('Lagoon', lambda nm: _clamp(1 - 0.42 * _sig((nm - 596) / 16) - 0.1 * _sig((418 - nm) / 8)
                                                - 0.12 * _gau(nm, 470, 30)), strength=2.0, shift=26),
}

DENSITY = 1.35        # as the app; the strengths are set for the engine (light
                      # through the glass everywhere, then the lab), not the app's tint
EDGE_DENSITY = 1.15
EDGE_FROM = 0.2
# How strongly the glass shows on each kind of film. Negatives: the lab
# prints out part of it later (Stock.lab_glass). Slides and instant film
# are the picture itself, so the glass is a touch lighter there.
TYPE_SCALE = {'negative': 1.0, 'mono': 2.2, 'slide': 0.65, 'instant': 0.65}
GLOW = 0.12           # light scattered in the glass, in its colour
GLOW_FROM = 0.45      # linear level where bright parts start to glow
GLOW_SIZE = 0.035     # of the frame's short side


def _layer(c, nm):
    if c == 0:
        return _gau(nm, 600, 36) + 0.08 * _gau(nm, 445, 20)
    return _gau(nm, 545, 38) if c == 1 else _gau(nm, 452, 28)


def _spectrum(k, nm):
    no_red, no_blue = _sig((585 - nm) / 14), _sig((nm - 492) / 12)
    return (1.0, no_red, 1 - no_blue * no_red, no_blue, 1 - no_red, no_blue * no_red, 1 - no_blue)[k]


# (spectrum, layer) pairs: white r g b, cyan g b, magenta r b, yellow r g, red r, green g, blue b.
_PAIRS = [(0, 0), (0, 1), (0, 2), (1, 1), (1, 2), (2, 0), (2, 2), (3, 0), (3, 1), (4, 0), (5, 1), (6, 2)]


def logs(g: Glass, shift_nm: float, scale: float) -> np.ndarray:
    """What each pair lets through, as natural logs times [scale]."""
    out = []
    for k, c in _PAIRS:
        through = total = 0.0
        for nm in range(400, 701, 10):
            s = _layer(c, nm) * _spectrum(k, nm)
            through += s * g.transmission(nm + shift_nm)
            total += s
        out.append(scale * math.log(max(1e-4, through / total)))
    return np.array(out, np.float32)


def through(lin, t):
    """Linear RGB through a glass (t: 12 log transmissions): each pixel split
    into white + one of cyan/magenta/yellow + one of red/green/blue."""
    e = np.exp(t)
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    m = np.minimum(np.minimum(r, g), b)
    out = m[..., None] * e[None, None, 0:3]
    rmin = (r <= g) & (r <= b)
    gmin = ~rmin & (g <= b)
    bmin = ~rmin & ~gmin
    # second-smallest minus smallest: the secondary (cyan, magenta or yellow)
    k = np.where(rmin, np.minimum(g, b), np.where(gmin, np.minimum(r, b), np.minimum(r, g))) - m
    out[..., 0] += k * np.where(gmin, e[5], np.where(bmin, e[7], 0))
    out[..., 1] += k * np.where(rmin, e[3], np.where(bmin, e[8], 0))
    out[..., 2] += k * np.where(rmin, e[4], np.where(gmin, e[6], 0))
    # largest minus second: the primary
    top = np.maximum(np.maximum(r, g), b)
    second = np.where(rmin, np.minimum(g, b), np.where(gmin, np.minimum(r, b), np.minimum(r, g)))
    p = top - second
    is_r = (r >= g) & (r >= b)
    is_g = ~is_r & (g >= b)
    is_b = ~is_r & ~is_g
    out[..., 0] += p * np.where(is_r, e[9], 0)
    out[..., 1] += p * np.where(is_g, e[10], 0)
    out[..., 2] += p * np.where(is_b, e[11], 0)
    return out


def blur(img, sigma):
    import cv2
    return cv2.GaussianBlur(img, (0, 0), sigma) if sigma > 0.3 else img


def apply(lin, name, stock, short_px, report):
    """The glass on the scene light. Leaves report.glass_cast (per-layer
    stops of white light through the middle of the glass) for the meter and
    the lab."""
    g = GLASSES[name]
    scale = DENSITY * g.strength * TYPE_SCALE.get(stock.type, 1.0)
    mid = logs(g, 0.0, scale)
    rim = logs(g, g.shift, scale * EDGE_DENSITY)
    h, w = lin.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    cy, cx = (h - 1) / 2, (w - 1) / 2
    rad = np.sqrt(((yy - cy) ** 2 + (xx - cx) ** 2) / (cy * cy + cx * cx))
    x = np.clip((rad - EDGE_FROM) / (1 - EDGE_FROM), 0, 1)
    mix = (x * x * (3 - 2 * x))[..., None]
    out = through(lin, mid) * (1 - mix) + through(lin, rim) * mix
    # Bright parts glow into their surroundings in the glass's colour.
    tint = np.exp(mid[0:3])
    tint = tint / tint.max()
    bright = np.maximum(lin.max(axis=-1) - GLOW_FROM, 0)
    out = out + GLOW * blur(bright, GLOW_SIZE * short_px)[..., None] * tint[None, None, :]
    report.glass_cast = (mid[0:3] / math.log(2)).astype(np.float32)
    return out.astype(np.float32)
