"""Calibration tools shared by the stock compiler and the checks: a colour
chart, OKLab, and the per-pixel part of the chain (no blur, grain or lens)."""
import math

import numpy as np

from . import engine as E

# 24-patch chart in sRGB (published averages of the classic colour checker).
CHART = np.array([
    [115, 82, 68], [194, 150, 130], [98, 122, 157], [87, 108, 67], [133, 128, 177], [103, 189, 170],
    [214, 126, 44], [80, 91, 166], [193, 90, 99], [94, 60, 108], [157, 188, 64], [224, 163, 46],
    [56, 61, 150], [70, 148, 73], [175, 54, 60], [231, 199, 31], [187, 86, 149], [8, 133, 161],
    [243, 243, 242], [200, 200, 200], [160, 160, 160], [122, 122, 121], [85, 85, 85], [52, 52, 52]],
    np.float32) / 255
NAMES = ('dark skin,light skin,blue sky,foliage,blue flower,bluish green,orange,purplish blue,'
         'moderate red,purple,yellow green,orange yellow,blue,green,red,yellow,magenta,cyan,'
         'white,neutral 8,neutral 6.5,neutral 5,neutral 3.5,black').split(',')
# Extra memory colours for fitting (phone-photo sRGB): a clear sky, bright
# foliage, and two saturated lights the chart doesn't reach (a paper lantern,
# a red neon sign) so the fit can't buy chart hues by turning them magenta.
EXTRA = np.array([[103, 160, 228], [120, 160, 60], [245, 120, 45], [225, 40, 45]], np.float32) / 255
EXTRA_NAMES = ('clear sky', 'bright foliage', 'lantern', 'red light')
# Scene light for the chart: neutral 5 at 18% grey.
CHART_LIN = E.srgb_to_lin(CHART) * (E.GREY / float(E.srgb_to_lin(np.float32(122 / 255))))


def oklab(lin):
    m1 = np.array([[0.4122214708, 0.5363325363, 0.0514459929], [0.2119034982, 0.6806995451, 0.1073969566],
                   [0.0883024619, 0.2817188376, 0.6299787005]])
    m2 = np.array([[0.2104542553, 0.7936177850, -0.0040720468], [1.9779984951, -2.4285922050, 0.4505937099],
                   [0.0259040371, 0.7827717662, -0.8086757660]])
    return np.cbrt(np.maximum(np.asarray(lin, np.float64) @ m1.T, 0)) @ m2.T


def native(st):
    """The light a stock is made for: its look is defined (and fitted) there."""
    return 'tungsten' if st.balance == 'tungsten' else 'day'


def points(lin, st, err=0.0, light=None):
    """Scene-linear colours (N x 3) -> display-linear, through exposure, layer
    curves, lab, print/view and scanner levels. Camera-source light."""
    light = light or native(st)
    rep = E.Report()
    film = E.LIGHTS['tungsten'] if st.balance == 'tungsten' else E.LIGHTS['day']
    rep.cast = (np.array(E.LIGHTS[light], np.float32) - np.array(film, np.float32))
    lin = np.asarray(lin, np.float32)[None] * np.float32(2 ** err) * np.exp2(rep.cast).astype(np.float32)
    x = E.layer_exposure(lin, st)
    dens = np.stack([E.curve(x[..., c], st, c) for c in range(x.shape[2])], 2)
    d = E.view(dens, st, err, rep)
    return E.scan(d, st, rep.black, sharpen=False)[0]


def chroma_ratio(st, out=None):
    """Median OKLab chroma of the chart's colour patches, out / in."""
    out = points(CHART_LIN, st) if out is None else out
    a, b = oklab(E.srgb_to_lin(CHART)), oklab(out)
    ca, cb = np.hypot(a[:18, 1], a[:18, 2]), np.hypot(b[:18, 1], b[:18, 2])
    return float(np.median(cb / ca))


def solve_interimage(st, target):
    """Interlayer effect that gives the stock its target saturation."""
    lo, hi = -0.6, 2.0
    for _ in range(30):
        mid = (lo + hi) / 2
        st.interimage = mid
        if chroma_ratio(st) < target:
            lo = mid
        else:
            hi = mid
    st.interimage = (lo + hi) / 2
    return st.interimage


def hue_shift(st, exposure=0.0):
    """Hue moves (degrees, OKLab) of the colour patches and extras."""
    cols = np.concatenate([CHART[:18], EXTRA])
    lin = E.srgb_to_lin(cols) * (E.GREY / float(E.srgb_to_lin(np.float32(122 / 255))))
    out = points(lin * np.float32(2 ** exposure), st, err=0.0)
    a, b = oklab(lin), oklab(out)
    return (np.degrees(np.arctan2(b[:, 2], b[:, 1]) - np.arctan2(a[:, 2], a[:, 1])) + 180) % 360 - 180


def fit_colour(st):
    """Stock compiler, colour part: solve the layer-mixing matrix (how much
    each layer sees of its neighbours' light, rows summing to 1 so greys stay
    grey, overlap only) and the interlayer strength so the stock hits its saturation and
    its signature hue moves (st.hues, degrees; every other colour holds its
    hue). Small Levenberg-Marquardt fit with a pull toward the stock's own
    matrix, on the chart at normal exposure and one stop over."""
    names = list(NAMES[:18]) + list(EXTRA_NAMES)
    want = np.zeros(len(names))
    weight = np.full(len(names), 0.5)
    for k, v in (st.hues or {}).items():
        want[names.index(k)] = v
        weight[names.index(k)] = 1.5
    weight[names.index('clear sky')] = max(weight[names.index('clear sky')], 1.0)
    for k in ('lantern', 'red light'):
        weight[names.index(k)] = 1.0
    weight[names.index('cyan')] = 1.0
    # Crosstalk the layers can physically have: neighbouring spectral
    # sensitivities overlap (red/green, green/blue) and a little blue leaks
    # past the yellow filter into the red layer; the top (blue) layer has no
    # red sensitivity at all. Overlap only adds light (never below zero: a
    # negative term starves a layer under a bright pure colour, and an orange
    # lantern turns crimson). Extra saturation comes from the interlayer
    # effect, which works in log exposure and can't starve a layer.
    off = [(0, 1), (0, 2), (1, 0), (1, 2), (2, 1)]
    top = np.array([0.15, 0.05, 0.15, 0.15, 0.15])
    m0 = np.array(st.matrix, np.float64)
    start = np.clip(np.array([m0[i, j] for i, j in off]) / top, 0.05, 0.95)
    p0 = np.log(start / (1 - start))
    target = st.saturation or chroma_ratio(st)

    pairs = [(0, 1), (0, 2), (1, 0), (1, 2), (2, 0), (2, 1)]

    # Interimage stays within 0..1.6 (real films never anti-saturate);
    # each pairwise inhibition within 0..0.4.
    def apply(p):
        m = np.zeros((3, 3))
        for (i, j), v, h in zip(off, p[:5], top):
            m[i, j] = h / (1 + math.exp(-v))
        for i in range(3):
            m[i, i] = 1 - m[i].sum()
        st.matrix = tuple(tuple(float(v) for v in r) for r in m)
        st.interimage = 0.8 + 0.8 * math.tanh(p[5])
        a = np.zeros((3, 3))
        for (i, j), v in zip(pairs, p[6:]):
            a[i, j] = 0.4 / (1 + math.exp(-v))
        st.inhibit = tuple(tuple(float(v) for v in r) for r in a)

    def resid(p):
        apply(p)
        r0 = (hue_shift(st, 0.0) - want) * weight / 6
        r1 = (hue_shift(st, 1.0) - want) * weight / 12
        rs = [(chroma_ratio(st) - target) * 40]
        return np.concatenate([r0, r1, rs, (p[:5] - p0) * 0.15, (p[6:] + 3) * 0.1])

    p = np.concatenate([p0, [math.atanh(min(max((st.interimage - 0.8) / 0.8, -0.95), 0.95))], np.full(6, -3.0)])
    n = len(p)
    lam = 1e-2
    r = resid(p)
    for _ in range(25):
        jac = np.empty((len(r), n))
        for k in range(n):
            q = p.copy()
            q[k] += 1e-3
            jac[:, k] = (resid(q) - r) / 1e-3
        a = jac.T @ jac
        step = np.linalg.solve(a + lam * np.diag(np.diag(a) + 1e-9), -jac.T @ r)
        q = p + step
        rq = resid(q)
        if rq @ rq < r @ r:
            p, r, lam = q, rq, lam * 0.4
            if np.abs(step).max() < 1e-4:
                break
        else:
            lam *= 4
    apply(p)
    return st
