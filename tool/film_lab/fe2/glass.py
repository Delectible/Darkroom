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
    vivid: float = 0.0                        # extra colour separation (enhancer glasses)
    # Black and white film: the glass as a contrast filter (its own curve if
    # the colour glass would be too timid), how dense, the paper grade it
    # suggests (gamma factor) and a darkroom toner (shadow, highlight colour).
    mono: Callable[[float], float] = None
    mono_strength: float = 1.0
    contrast: float = 1.0
    tone: tuple = ((1.0, 1.0, 1.0), (1.0, 1.0, 1.0))
    mono_glow: float = 0.0                    # B&W: soft-focus glow round light parts
    mono_ir: float = 0.0                      # B&W: leaves glow white, as on infrared film


GLASSES = {
    # Amber. B&W: a yellow filter (skies a touch deeper, skin smooth), sepia.
    'honey': Glass('Honey', lambda nm: 0.17 + 0.83 * _clamp((nm - 400) / 300) ** 2.1, shift=-18,
                   mono_strength=1.0, tone=((1.06, 0.98, 0.86), (1.03, 1.0, 0.92))),
    # Orange with a violet leak. B&W: a deep red filter (near-black skies,
    # glowing skin and brick), a hard grade, cold selenium blacks.
    'sunset': Glass('Sunset', lambda nm: _clamp(0.22 + 0.78 * _sig((nm - 568) / 16) + 0.22 * _gau(nm, 425, 22)),
                    shift=-26, mono=lambda nm: 0.02 + 0.98 * _sig((nm - 598) / 9), mono_strength=1.0,
                    contrast=1.18, tone=((0.97, 0.96, 1.04), (1.0, 1.0, 1.0))),
    # A colour enhancer (didymium): a narrow cut in the yellow and a light
    # one in the cyan, so reds and pinks bloom and greens come out pure and
    # bright, with a pink blush. B&W: a magenta filter (greens go dark,
    # skin and blossom go pale), soft focus, a soft grade, a rose split tone.
    'rose': Glass('Rose', lambda nm: _clamp(1 - 0.85 * _gau(nm, 582, 11) - 0.25 * _gau(nm, 492, 16)
                                            - 0.3 * _gau(nm, 540, 28) - 0.42 * _gau(nm, 455, 28)),
                  strength=1.5, shift=-14, vivid=0.3,
                  mono=lambda nm: _clamp(1 - 0.9 * _gau(nm, 540, 34)), mono_strength=1.4, contrast=0.85,
                  mono_glow=0.45, tone=((1.08, 0.92, 0.98), (1.05, 0.98, 0.95))),
    # Cool violet: takes yellow-green and a good share of the red, so it
    # cools skin and warm light and turns skies and shadows violet. B&W: a
    # blue filter, like old orthochromatic plates (white skies, dark lips
    # and freckles, antique), blue cyanotype-like tone.
    'lilac': Glass('Lilac', lambda nm: _clamp(1 - 0.6 * _gau(nm, 565, 40) - 0.38 * _sig((nm - 612) / 14)),
                   strength=1.0, shift=30, mono=lambda nm: 0.04 + 0.96 * _sig((500 - nm) / 14), mono_strength=1.0,
                   contrast=1.05, tone=((0.80, 0.93, 1.14), (0.96, 1.0, 1.05))),
    # Teal. B&W: a deep green filter plus a nod to infrared film: leaves and
    # grass glow white, skies, skin and reds go dark; a cool green-grey print.
    'lagoon': Glass('Lagoon', lambda nm: _clamp(1 - 0.42 * _sig((nm - 596) / 16) - 0.1 * _sig((418 - nm) / 8)
                                                - 0.12 * _gau(nm, 470, 30)), strength=2.0, shift=26,
                    mono=lambda nm: 0.03 + 0.97 * _gau(nm, 530, 30), mono_strength=1.6, contrast=1.08, mono_ir=3.0,
                    tone=((0.84, 1.0, 0.96), (0.96, 1.0, 0.99))),
}

DENSITY = 1.35        # as the app; the strengths are set for the engine (light
                      # through the glass everywhere, then the lab), not the app's tint
EDGE_DENSITY = 1.15
EDGE_FROM = 0.2
# How strongly the glass shows on each kind of film. Negatives: the lab
# prints out part of it later (Stock.lab_glass). Slides and instant film
# are the picture itself, so the glass is a touch lighter there.
TYPE_SCALE = {'negative': 1.0, 'slide': 0.65, 'instant': 0.65}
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


def logs(g: Glass, shift_nm: float, scale: float, mono=False) -> np.ndarray:
    """What each pair lets through, as natural logs times [scale]."""
    trans = g.mono if mono and g.mono else g.transmission
    out = []
    for k, c in _PAIRS:
        through = total = 0.0
        for nm in range(400, 701, 10):
            s = _layer(c, nm) * _spectrum(k, nm)
            through += s * trans(nm + shift_nm)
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
    mono = stock.type == 'mono'
    scale = DENSITY * (g.mono_strength if mono else g.strength * TYPE_SCALE.get(stock.type, 1.0))
    mid = logs(g, 0.0, scale, mono)
    rim = logs(g, g.shift, scale * EDGE_DENSITY, mono)
    h, w = lin.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    cy, cx = (h - 1) / 2, (w - 1) / 2
    rad = np.sqrt(((yy - cy) ** 2 + (xx - cx) ** 2) / (cy * cy + cx * cx))
    x = np.clip((rad - EDGE_FROM) / (1 - EDGE_FROM), 0, 1)
    mix = (x * x * (3 - 2 * x))[..., None]
    out = through(lin, mid) * (1 - mix) + through(lin, rim) * mix
    if mono and g.mono_ir:
        # Foliage reflects infrared strongly: the greener than red and blue a
        # thing is, the more light it gets back (chlorophyll's Wood effect).
        r, gg, b = lin[..., 0], lin[..., 1], lin[..., 2]
        leaf = np.maximum(gg - np.maximum(r, b), 0) / (gg + 1e-4)
        out = out + (g.mono_ir * leaf * gg)[..., None] * np.exp(mid[1])
    if g.vivid and not mono:
        # An enhancer's notch splits red from green more cleanly than the
        # seven smooth spectra can show: colours come apart a little more.
        y = (out @ np.array([0.2126, 0.7152, 0.0722], np.float32))[..., None]
        out = np.maximum(y + (out - y) * (1 + g.vivid), 0)
    # Bright parts glow into their surroundings in the glass's colour.
    tint = np.exp(mid[0:3])
    tint = tint / tint.max()
    bright = np.maximum(lin.max(axis=-1) - GLOW_FROM, 0)
    out = out + GLOW * blur(bright, GLOW_SIZE * short_px)[..., None] * tint[None, None, :]
    if mono and g.mono_glow:
        # A soft-focus look: light parts spread a gentle haze (as a diffusion
        # disc on a portrait lens), shadows keep their depth.
        soft = blur(out, 0.015 * short_px)
        out = out + g.mono_glow * np.maximum(soft - out, 0) + 0.25 * g.mono_glow * soft
    report.glass_cast = (mid[0:3] / math.log(2)).astype(np.float32)
    return out.astype(np.float32)


def tone(lin, name):
    """Black and white: the glass's darkroom toner on the finished print
    (linear display light), shadows to highlights, brightness kept."""
    s, h = (np.array(c, np.float32) for c in GLASSES[name].tone)
    rec = np.array([0.2126, 0.7152, 0.0722], np.float32)
    y = lin @ rec
    w = np.sqrt(np.clip(y, 0, 1))[..., None]
    col = s * (1 - w) + h * w
    col = col / (col @ rec)[..., None]
    return (y[..., None] * col).astype(np.float32)


def grade(stock, name):
    """Black and white: the paper grade the glass goes with."""
    from dataclasses import replace
    c = GLASSES[name].contrast
    return stock if c == 1.0 else replace(stock, paper_gamma=tuple(g * c for g in stock.paper_gamma))
