"""Film Engine 2 mock-up: one chain of physical stages for every film type.

Light travels: phone photo -> undo phone -> light source -> lens -> exposure
-> halation -> emulsion (sharpness, layer curves, grain) -> lab -> print or
direct view -> scan -> output. Every stage reads only data (Stock, Camera);
there is no per-stock code. Sizes are micrometres on the film, converted to
pixels from the format and scan resolution.

numpy + OpenCV, float32 throughout. This is a lab prototype: the app version
will be a GPU port of the same stages (docs/film_research/PLAN.md).
"""
from __future__ import annotations

import math
import time
from dataclasses import dataclass, field, replace

import cv2
import numpy as np

from . import glass as glass_stage
from . import ops

LOG2_10 = math.log10(2.0)          # stops -> log10 exposure
GREY = 0.18
REC709 = np.array([0.2126, 0.7152, 0.0722], np.float32)

# Light sources as casts in stops (r, g, b) relative to daylight.
LIGHTS = {
    'day': (0.0, 0.0, 0.0),
    'shade': (-0.15, 0.0, 0.25),
    'overcast': (-0.10, 0.0, 0.15),
    'tungsten': (0.75, 0.0, -1.05),
    'fire': (1.05, 0.05, -1.70),
    'sodium': (0.95, 0.15, -2.0),
    'mixed': (0.40, 0.08, -0.60),
    'fluorescent': (-0.10, 0.35, -0.10),
}


# --------------------------------------------------------------------------
# helpers

def srgb_to_lin(v):
    v = np.asarray(v, np.float32)
    return np.where(v <= 0.04045, v / 12.92, ((v + 0.055) / 1.055) ** 2.4).astype(np.float32)


def lin_to_srgb(v):
    v = np.clip(v, 0.0, 1.0)
    return np.where(v <= 0.0031308, v * 12.92, 1.055 * np.power(v, 1 / 2.4) - 0.055).astype(np.float32)


def blur(img, sigma):
    """Gaussian blur, sigma in pixels (ops.blur: wide ones on a shrunk copy)."""
    if img.ndim == 3 and img.shape[2] == 1:
        return blur(img[..., 0], sigma)[..., None]
    return ops.blur(img, sigma)


def softplus(u):
    return np.logaddexp(0.0, u).astype(np.float32)


def sigmoid(u):
    return (1.0 / (1.0 + np.exp(-u))).astype(np.float32)


def resize(img, w, h):
    sh, sw = img.shape[:2]
    interp = cv2.INTER_AREA if w < sw else cv2.INTER_CUBIC
    return cv2.resize(img, (w, h), interpolation=interp)


def radius2(h, w):
    """Squared distance from the centre, 1.0 at the corners."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    cy, cx = (h - 1) / 2, (w - 1) / 2
    return (((yy - cy) ** 2 + (xx - cx) ** 2) / (cy * cy + cx * cx)).astype(np.float32)


# --------------------------------------------------------------------------
# data

@dataclass
class Camera:
    """A camera body: how it exposes and what its lens does to light."""
    name: str
    mode: str = 'auto'            # 'auto' meters; 'fixed' has one setting
    aperture: float = 2.0         # widest (auto) or the only one (fixed)
    slowest: float = 1 / 30       # slowest handheld shutter (auto) or the only one (fixed)
    fastest: float = 1 / 1000
    smallest: float = 16.0        # smallest aperture (auto)
    bias: float = 0.0             # stops of deliberate over-exposure
    lens_f50: float = 70.0        # lens MTF50 at the centre, cycles/mm on the film
    lens_f50_edge: float = 45.0
    vignette: float = 0.35        # stops of fall-off at the corners
    glare: float = 0.006          # veiling glare: share of light spread evenly
    glow: float = 0.008           # lens glow around bright areas
    glow_mm: float = 0.6          # glow radius on the film
    lateral_ca: float = 0.0       # red/blue magnification error (fraction)
    distortion: float = 0.0       # barrel (+) distortion at the corners


@dataclass
class Stock:
    """A film, described only by data. type: negative, slide, mono, instant."""
    name: str
    type: str
    iso: float
    camera: Camera
    balance: str = 'day'               # 'day' or 'tungsten'
    frame_mm: float = 24.0             # short side of the frame
    scan_px: int = 2000                # short side of the lab scan
    # Light -> layer exposure. Rows sum to 1 (neutral stays neutral).
    matrix: tuple = ((1, 0, 0), (0, 1, 0), (0, 0, 1))
    mono_weights: tuple = (0.30, 0.55, 0.15)
    interimage: float = 0.15           # DIR colour effect: saturation in log exposure
    # Pairwise interlayer inhibition (log exposure): inhibit[c][j] is how much
    # layer j's extra exposure holds back layer c. Fitted by the compiler.
    inhibit: tuple = ((0, 0, 0), (0, 0, 0), (0, 0, 0))
    # Emulsion curve per layer (log10 exposure rel. to grey).
    gamma: tuple = (0.62, 0.62, 0.62)
    toe: tuple = (-1.05, -1.05, -1.05)  # where the toe bends (log10 E)
    toe_soft: float = 0.18
    shoulder: tuple = (1.9, 1.9, 1.9)
    shoulder_soft: float = 0.30
    dmin: tuple = (0.25, 0.65, 0.95)
    dmax: tuple = (3.2, 3.2, 3.2)      # slide/instant: density of black
    # Grain: two populations (big fast crystals and small slow ones).
    rms: float = 5.0                   # datasheet-style RMS granularity (x1000, 48 um)
    grain_um: tuple = (11.0, 6.0)      # dye-cloud size (sigma) of fast and slow grains
    fast_share: float = 0.55           # share of grain noise from the fast population at grey
    fast_until: float = 0.55           # log10 E above the toe where fast grains give way
    grain_shared: float = 0.85         # correlation of grain between colour layers (colour share ~0.3)
    grain_layers: tuple = (1.0, 1.0, 1.25)
    clump: float = 0.18                # skew of the grain (clumpy dark specks)
    mottle: float = 0.0                # instant: low-frequency unevenness (density)
    # Sharpness: emulsion MTF50 per layer, cycles/mm.
    f50: tuple = (40.0, 50.0, 55.0)
    adjacency: float = 0.12            # DIR edge effect gain
    adjacency_um: float = 20.0
    # Halation (share of light re-exposing each layer) and its spread.
    halation: tuple = (0.015, 0.005, 0.0)
    halation_um: float = 65.0
    halation_all: float = 1.0          # how much ordinary light joins in (1: all of it; bright light always does)
    halation_from: tuple = (0.3, 1.4)  # linear light: ordinary below the first, bright past the second (white is ~1)
    halation_reach: tuple = (1.0, 2.2, 4.5)  # the three glows' widths, times halation_um
    # Lab.
    lab_exposure: float = 0.9          # share of exposure error the lab prints out
    lab_colour: float = 0.65           # share of a warm cast the lab removes (warm light stays warm)
    lab_cool: float = 0.85             # share of a cool or green cast it removes
    lab_range: float = 3.0             # stops the printer can lift or lower
    lab_glass: float = 0.4             # share of a filter glass's cast the lab prints out
    # Print (negatives and mono) or the film itself (slide, instant).
    paper_gamma: tuple = (2.1, 2.1, 2.1)
    print_grey: float = 0.20           # reflectance a grey card prints at
    paper_dmin: float = 0.06
    paper_dmax: float = 2.3
    paper_toe: float = 0.20            # softness at white
    paper_shoulder: float = 0.28       # softness at black (lab scans keep more shadow than paper)
    dyes: tuple = ((1.0, 0.10, 0.02), (0.14, 1.0, 0.08), (0.06, 0.24, 1.0))
    saturation: float = None           # target chart chroma vs the phone photo
    hues: dict = None                  # signature hue moves, degrees (e.g. {'clear sky': -5})
    mid: float = 0.70                  # slide/instant: density of grey above the clear base
    scan_f50: float = 0.30             # scanner's own MTF50, cycles per scan pixel
    scan_sharpen: float = 0.30
    scan_black: float = 0.002          # where the scanner puts the deepest black (linear)
    scan_white: float = 0.90           # where it puts the frame's brightest highlights (0: no auto white)
    black_tint: float = 0.0            # 0: scanner neutralises black per channel; 1: keep the film's black colour
    tint: tuple = (0.0, 0.0, 0.0)      # paper/scan tint in density


def compile_stock(st: Stock) -> Stock:
    """Derived values, solved once per stock (the app would ship these baked).
    Slide/instant: slide each layer's curve along log E so grey sits at the
    same density above the clear base in every layer, so a stock's colour
    character comes only from its data (dmin/dmax/tint), never from an
    accident of three curves. Negatives are neutral by the printer lights."""
    if getattr(st, '_compiled', False):
        return st
    key = repr(st)
    if key in _COMPILED:
        return _COMPILED[key]
    st = replace(st)
    if st.type in ('slide', 'instant'):
        base = min(st.dmin)
        xs = np.linspace(-4, 4, 8001, dtype=np.float32)
        toe, sh = list(st.toe), list(st.shoulder)
        for c in range(3):
            d = curve(xs, st, c)                      # falls with exposure
            x0 = float(np.interp(-(base + st.mid), -d, xs))
            toe[c] -= x0
            sh[c] -= x0
        st.toe, st.shoulder = tuple(toe), tuple(sh)
    if st.saturation and st.type != 'mono':
        from .calib import fit_colour, solve_interimage
        solve_interimage(st, st.saturation)
        if st.hues is not None:
            fit_colour(st)
    st._compiled = True
    _COMPILED[key] = st
    return st


_COMPILED = {}


@dataclass
class Shot:
    """Everything the phone tells us about one photo."""
    ev: float                     # scene EV at ISO 100
    light: str = 'day'
    source: str = 'phone'         # 'phone' (multi-frame, tone-mapped) or 'camera'
    phone_keep: float = 0.3       # share of the light's cast the phone left in
    glass: str = None             # Colour filter lens glass (fe2.glass.GLASSES), or None
    flash: bool = False           # the flash fired: the subject is lit by daylight-balanced flash


@dataclass
class Report:
    times: dict = field(default_factory=dict)
    exposure: float = 0.0
    camera_ev: float = 0.0
    notes: list = field(default_factory=list)


# --------------------------------------------------------------------------
# stages

def undo_phone(lin, shot, short_px, meter):
    """Phone photos are tone-mapped: blown highlights, squeezed contrast.
    Give blown areas back some energy (only where the light itself clipped,
    judged by luminance, so a deep blue sky with a clipped blue channel is
    left alone) and restore large-scale contrast. Everything is smooth: no
    masks with hard edges."""
    def smooth(v, lo, hi):
        v = np.clip((v - lo) / (hi - lo), 0, 1)
        return v * v * (3 - 2 * v)
    # A gentle lift for the phone's rolled-off highlights, and a strong one
    # only where the light itself clipped over an area (sun, blown sky).
    # Per pixel, so the boost stays on what clipped and doesn't bloom onto
    # the haze or leaves around it.
    y = (lin * REC709).sum(2)
    c = smooth(y, 0.72, 0.98)
    clip = smooth(y, 0.90, 0.99)
    core = blur(clip, short_px * 0.004)
    gain = 1 + 1.2 * c * c + 5.0 * clip * core * core
    out = lin * gain[..., None]
    # A saturated colour with one channel at the clip (red lantern, deep blue
    # sky) was brighter in that channel than the file says: extend it a
    # little so bright colours keep their hue and depth through the film.
    # Worked out on a smoothed copy: per pixel this steep gain magnifies the
    # file's JPEG colour blocks into visible bands in blue skies. A gentle
    # per-pixel weight keeps it off darker neighbours.
    soft = blur(lin, short_px * 0.012)
    mx, mn = soft.max(axis=2, keepdims=True), soft.min(axis=2, keepdims=True)
    sat = (mx - mn) / np.maximum(mx, 1e-4)
    out = out * (1 + 0.7 * smooth(soft, 0.86, 0.99) * smooth(lin, 0.45, 0.8) * sat)
    if shot.source == 'phone':
        ly = np.log2(np.maximum((out * REC709).sum(2), 1e-4))
        base = blur(ly, short_px * 0.04)
        if 'ref' not in meter:
            meter['ref'] = float(np.median(base))
        ref = meter['ref']
        out *= np.exp2(0.28 * (base - ref))[..., None]
    return out


def light_cast(lin, shot, stock, report):
    """Put back the cast the phone removed, as the film sees it."""
    # Flash is daylight: on the subject it outshines the room's light.
    light = 'day' if shot.flash else shot.light
    cast = np.array(LIGHTS.get(light, LIGHTS['day']), np.float32)
    film = np.array(LIGHTS['tungsten'] if stock.balance == 'tungsten' else LIGHTS['day'], np.float32)
    recorded = cast - film                               # what reaches the film
    restore = cast * (1 - shot.phone_keep) - film        # from the phone's version
    report.cast = recorded
    return lin * np.exp2(restore)[None, None, :]


def lens(lin, cam, stock, px_mm, meter):
    h, w = lin.shape[:2]
    r2 = radius2(h, w)
    if cam.distortion or cam.lateral_ca:
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        cy, cx = (h - 1) / 2, (w - 1) / 2
        out = np.empty_like(lin)
        for c, ca in enumerate((cam.lateral_ca, 0.0, -cam.lateral_ca)):
            k = (1 + cam.distortion * r2) / (1 + cam.distortion) + ca
            out[..., c] = ops.remap(lin[..., c], cx + (xx - cx) * k, cy + (yy - cy) * k)
        lin = out
    lin = lin * np.exp2(-cam.vignette * r2)[..., None]
    if cam.glow:
        lin = lin + cam.glow * blur(lin, cam.glow_mm * px_mm)
    if 'mean' not in meter:
        meter['mean'] = lin.mean(axis=(0, 1), dtype=np.float64).astype(np.float32)
    if cam.glare:
        lin = lin * (1 - cam.glare) + cam.glare * meter['mean'][None, None, :]
    return lin, r2


def exposure(cam, stock, shot, report):
    """Stops of over (+) or under (-) exposure the camera gives the film."""
    iso = math.log2(stock.iso / 100)
    if cam.mode == 'fixed':
        cam_ev = math.log2(cam.aperture ** 2 / cam.slowest) - iso
    else:
        lo = math.log2(cam.aperture ** 2 / cam.slowest) - iso
        hi = math.log2(cam.smallest ** 2 / cam.fastest) - iso
    # A filter glass takes light: an auto camera's meter reads through it
    # and opens up; a fixed camera just gives the film less.
    cast = getattr(report, 'glass_cast', None)
    factor = 0.0 if cast is None else -math.log2(float(REC709 @ np.exp2(cast)))
    if cam.mode != 'fixed':
        cam_ev = min(max(shot.ev - factor, lo), hi)
    err = shot.ev - factor - cam_ev + cam.bias
    if shot.flash:
        # The flash is sized for the frame: the subject comes out as the
        # camera means it to, whatever the room's light.
        err = cam.bias
    report.glass_factor = factor
    # Never worse than 3 stops under: below that the app fires the flash
    # (or the shot would be unusable), so the engine stops there.
    err = max(-3.0, min(err, 5.0))
    report.exposure, report.camera_ev = err, cam_ev
    return err


def spill(lin, stock):
    """The light that reaches the film base and comes back: all of the bright
    light, only `halation_all` of the rest (one weight for all three colours,
    a soft start, so no edge and no hue shift)."""
    lo, hi = stock.halation_from
    t = np.clip((lin.max(axis=2, keepdims=True) - lo) / (hi - lo), 0, 1)
    m = t * t * (3 - 2 * t)
    return (lin * (stock.halation_all + (1 - stock.halation_all) * m)).astype(np.float32)


def halation(lin, stock, px_mm):
    h = np.array(stock.halation, np.float32)
    if not h.any():
        return lin
    s = stock.halation_um / 1000 * px_mm
    src = spill(lin, stock) if stock.halation_all < 1 else lin
    a, b, c = stock.halation_reach
    halo = blur(src, a * s) + 0.5 * blur(src, b * s) + 0.25 * blur(src, c * s)
    return lin + halo / 1.75 * h[None, None, :]


def system_sigmas(f50, px_mm):
    """Two-Gaussian fit of a film/lens MTF with the given MTF50 (c/mm)."""
    return (0.38, 0.085 / f50 * px_mm), (0.62, 0.26 / f50 * px_mm)


def sharpness(lin, stock, cam, px_mm, r2):
    """Optical + emulsion sharpness, per layer, before grain forms. Each layer
    is two Gaussians (system_sigmas); towards the corners the softer edge
    lens takes over."""
    n = lin.shape[2]

    def sigmas(lens_f50):
        s1, s2 = [], []
        for c in range(n):
            f_film = stock.f50[min(c, len(stock.f50) - 1)]
            f_c = 1 / math.sqrt(1 / f_film ** 2 + 1 / lens_f50 ** 2)
            (_, a), (_, b) = system_sigmas(f_c, px_mm)
            s1.append(a)
            s2.append(b)
        return s1, s2

    def two(s1, s2):
        return 0.38 * ops.gauss(lin, s1) + 0.62 * ops.gauss(lin, s2)

    out = two(*sigmas(cam.lens_f50))
    if cam.lens_f50_edge < cam.lens_f50:
        edge = np.clip(r2, 0, 1)[..., None]
        out = out * (1 - edge) + two(*sigmas(cam.lens_f50_edge)) * edge
    return out.astype(np.float32)


def layer_exposure(lin, stock):
    """Light -> log10 exposure of each layer, relative to grey."""
    if stock.type == 'mono':
        e = (lin * np.array(stock.mono_weights, np.float32)).sum(2, keepdims=True)
    else:
        m = np.array(stock.matrix, np.float32)
        e = lin @ m.T
    # Smooth floor: a crosstalk matrix can push a pure colour's exposure in
    # another layer to zero or below; fold it softly onto a tiny exposure.
    e = 0.5 * (e + np.sqrt(e * e + 1e-6))
    x = np.log10(np.maximum(e, 1e-6) / GREY).astype(np.float32)
    if stock.type != 'mono' and stock.interimage:
        # Interlayer (DIR) effect: each layer pushed away from the others in
        # log exposure. Anchored on the middle layer so hues hold (orange
        # stays orange) while saturation rises; neutrals are untouched.
        # DIR inhibitor is released as dye forms, so the effect is weak in
        # the thin shadows and grows with density (scaled to 1 at grey).
        n = np.median(x, axis=2, keepdims=True)
        t = float(np.mean(stock.toe))
        w = sigmoid((n - t - 0.9) / 0.35) / float(sigmoid(np.float32((-t - 0.9) / 0.35)))
        x = n + (1 + stock.interimage * w) * (x - n)
        a = np.array(stock.inhibit, np.float32)
        if a.any():
            # Layer j developing more than layer c releases inhibitor into c:
            # c falls by a[c, j] times the gap. Neutrals have no gap, so they
            # stay neutral; it works in log exposure, so a bright pure colour
            # can't starve a layer.
            gap = x[..., None, :] - x[..., :, None]          # [..., c, j] = x_j - x_c
            x = x - w * (np.maximum(gap, 0) * a).sum(-1)
    return x


def curve(x, stock, c):
    """Density of layer c at log exposure x (negatives rise, positives fall)."""
    g, t, s = stock.gamma[c], stock.toe[c], stock.shoulder[c]
    wt, ws = stock.toe_soft, stock.shoulder_soft
    rise = wt * softplus((x - t) / wt) - ws * softplus((x - s) / ws)
    if stock.type in ('negative', 'mono'):
        return stock.dmin[c] + g * rise
    top = stock.dmax[c]
    return np.maximum(top - g * rise, stock.dmin[c])


def grain(dens, x, stock, px_um, seed):
    """Grain formed in the emulsion, in density: two crystal populations whose
    noise follows how much of each has developed (p(1-p)), so shadows get the
    big fast grains and the grain changes shape with tone. The noise comes
    from the shared tile (ops.noise), blurred to the dye-cloud size and
    scaled back to unit variance."""
    h, w, n = dens.shape
    sigma_px = stock.rms / 1000 * math.sqrt(1810.0 / (px_um * px_um))
    sizes = [u / px_um for u in stock.grain_um]

    def field(size, k):
        t = ops.noise(h, w, seed, k)                     # shared, own r, g, b
        if n == 1:
            z = t[..., :1]
        else:
            rho = stock.grain_shared
            z = math.sqrt(rho) * t[..., :1] + math.sqrt(1 - rho) * t[..., 1:4]
        z = np.ascontiguousarray(z)
        z = ops.gauss(z, size).reshape(h, w, -1) / np.float32(ops.noise_std(size))
        # Clumpy specks belong to the dense slow grains; the sparse fast
        # grains in the shadows read as soft mottle on a scan, not salt.
        if stock.clump and k == 1:
            z = (z + stock.clump * (z * z - 1)) / np.float32(math.sqrt(1 + 2 * stock.clump ** 2))
        return z.astype(np.float32)

    fast = field(sizes[0], 0)
    slow = field(sizes[1], 1)

    # How developed each population is along the curve. Grains sit at random
    # (Poisson), so grain variance follows the developed density, easing off
    # where grains start to overlap. Fast crystals develop first (shadows),
    # slow ones need more light. Scaled so grey has exactly the stock's RMS.
    reversal = stock.type in ('slide', 'instant')

    def pops(u):
        pf = sigmoid((u - 0.1) / 0.25)
        ps = sigmoid((u - stock.fast_until - 0.6) / 0.35)
        if reversal:   # dye forms where the film was NOT exposed
            pf, ps = 1 - pf, 1 - ps
        # Negatives: the few big grains in the toe are what a lab scan shows
        # most, so shadows look as grainy as mid-tones (they do on real scans)
        # and highlights, where grains overlap, are calmer. Clear film below
        # the toe has almost no grains, so no grain there.
        lift = (1 + 2.5 * sigmoid((0.85 - u) / 0.22) * sigmoid((u - 0.3) / 0.12)) ** 2 if not reversal else 1.0
        return pf * (1 - 0.9 * pf) * lift, ps * (1 - 0.9 * ps)

    out = dens.copy()
    for c in range(n):
        t = stock.toe[c] if c < len(stock.toe) else stock.toe[0]
        gf0, gs0 = pops(np.float32(-t))
        wf, ws = stock.fast_share / max(float(gf0), 1e-4), (1 - stock.fast_share) / max(float(gs0), 1e-4)
        gf, gs = pops(x[..., c] - t)
        k = sigma_px * (stock.grain_layers[c] if n > 1 else 1.0)
        out[..., c] += k * (np.sqrt(wf * gf) * fast[..., c] + np.sqrt(ws * gs) * slow[..., c])
    if stock.mottle:
        m = ops.noise(-(-h // 16), -(-w // 16), seed, 2)[..., 0].copy()
        m = ops.gauss(m, 3.0) / np.float32(ops.noise_std(3.0))
        out += (stock.mottle * ops.up(m, 16, w, h))[..., None]
    return out


def adjacency(dens, stock, px_um):
    if not stock.adjacency:
        return dens
    s = stock.adjacency_um / px_um
    return dens + stock.adjacency * (dens - blur(dens, s))


def printer_lights(stock, err, report):
    """The lab's per-frame correction: the negative density it prints as grey.
    The lab reads the negative itself, so it sees a grey card exactly as the
    film recorded it (cast, layer mix and interlayer effects included), and
    takes out most of the exposure error and part of the colour cast."""
    lift = max(-stock.lab_range, min(stock.lab_range, stock.lab_exposure * err))
    cast = getattr(report, 'cast', np.zeros(3, np.float32))
    alpha = stock.lab_colour if cast[0] - cast[2] > 0 else stock.lab_cool
    glass = getattr(report, 'glass_cast', None)
    tilt = alpha * cast
    if glass is not None:   # part of a filter glass's colour (not its darkening)
        tilt = tilt + stock.lab_glass * (glass + getattr(report, 'glass_factor', 0.0))
    grey = GREY * np.exp2(lift + tilt).astype(np.float32)
    if stock.type == 'mono':
        grey = np.full(3, GREY * 2 ** lift, np.float32)
    x = layer_exposure(grey[None, None, :], stock)
    report.lab_lift = lift
    return np.array([float(curve(x[..., c], stock, c)[0, 0]) for c in range(x.shape[2])], np.float32)


def paper(x, stock, c):
    """Print density of channel c at print log exposure x (0 = grey)."""
    g = stock.paper_gamma[c]
    span = (stock.paper_dmax - stock.paper_dmin) / g
    # Place grey (0) so it prints at the lab's grey (a touch brighter than
    # 18%: lab scans run slightly bright).
    target = -math.log10(stock.print_grey)
    wt, ws = stock.paper_toe, stock.paper_shoulder
    # Solve for the toe position numerically (monotonic).
    xs = np.linspace(-3, 3, 6001, dtype=np.float32)

    def raw(z, t0):
        return wt * softplus((z - t0) / wt) - ws * softplus((z - t0 - span) / ws)

    rr = raw(xs, 0.0) * g
    t0 = -float(np.interp(target, rr, xs))
    return stock.paper_dmin + g * raw(x, t0)


def develop(x, stock, seed, px_um, with_grain=True):
    """Layer densities with grain and edge effects."""
    n = x.shape[2]
    dens = np.stack([curve(x[..., c], stock, c) for c in range(n)], axis=2)
    if with_grain:
        dens = grain(dens, x, stock, px_um, seed)
    return adjacency(dens, stock, px_um)


def view(dens, stock, err, report):
    """Negative -> print, or positive viewed directly; returns density above
    white of the viewed picture. Also works out the density of the darkest
    thing on this frame (unexposed film) for the scanner's black point."""
    n = dens.shape[2]
    if stock.type in ('negative', 'mono'):
        p = printer_lights(stock, err, report)

        def look(dn):
            # Denser negative -> less light on the paper. Grey prints as grey.
            return np.stack([paper(-(dn[..., c] - p[c]), stock, c) for c in range(n)], -1) - stock.paper_dmin
        unexposed = np.array(stock.dmin[:n], np.float32)
    else:
        # Slide / instant: the film is the picture. A scanner can still nudge
        # brightness a little.
        lift = max(-stock.lab_range, min(stock.lab_range, stock.lab_exposure * err))
        report.lab_lift = lift
        mid = np.array([float(curve(np.array([0.0], np.float32), stock, c)[0]) for c in range(n)], np.float32)
        shifted = np.array([float(curve(np.array([err * LOG2_10], np.float32), stock, c)[0]) for c in range(n)],
                           np.float32)
        frac = (lift / err) if abs(err) > 1e-3 else 0.0
        shift = (shifted - mid) * frac
        base = min(stock.dmin)

        def look(dn):
            return dn - shift - base
        unexposed = np.array(stock.dmax[:n], np.float32)

    dyes = np.array(stock.dyes, np.float32)
    dyes = dyes / dyes.sum(axis=1, keepdims=True)
    tint = np.array(stock.tint, np.float32)

    def finish(dv):
        if n == 1:
            return np.repeat(dv, 3, axis=-1) + tint
        return dv @ dyes.T + tint

    black = finish(look(unexposed[None, None, :]))[0, 0]
    report.black = black + stock.black_tint * (black.mean() - black)
    return finish(look(dens))


def scan(d, stock, black, sharpen=True, meter=None):
    """Lab scanner: a little sharpening in density, then display light with
    the black point set per frame on the film's own black (unexposed film),
    the way lab scanners read the film base: an underexposed frame comes back
    grainy and flat but its blacks stay black."""
    if sharpen:
        # The scanner's optics and sensor soften film detail and grain alike
        # (Gaussian with the scanner's MTF50), then the lab sharpens a little.
        d = blur(d, 0.1874 / stock.scan_f50)
        if stock.scan_sharpen:
            d = d + stock.scan_sharpen * (d - blur(d, 1.2))
    lin = np.power(10.0, -d).astype(np.float32)
    lb = np.power(10.0, -np.asarray(black, np.float32))
    lin = np.maximum((lin - lb) / (1 - lb), 0)
    # White point: like a lab scanner's auto levels, lift a frame whose
    # brightest highlights print greyer than paper white (up to a third of
    # a stop), so clouds look white, not grey. Frames with real highlights
    # (lamps, sun, snow) are left alone.
    if stock.scan_white:
        if meter is None:            # chart points (calibration)
            top = float(np.percentile(lin[::4, ::4] @ REC709, 99.5))
        else:
            if 'white' not in meter:
                meter['white'] = float(np.percentile(lin @ REC709, 99.5))
            top = meter['white']
        lin = lin * min(max(stock.scan_white / max(top, 1e-4), 1.0), 1.26)
    return stock.scan_black + (1 - stock.scan_black) * lin


# --------------------------------------------------------------------------

PROXY = 384     # short side of the metering copy (at least)


def render(srgb8, stock: Stock, shot: Shot, seed=1, out_short=None, proxy=None):
    """Full chain for one photo. srgb8: HxWx3 uint8. Returns (uint8 sRGB, Report).
    The frame is resized to the stock's scan size in 8-bit sRGB (the app does
    that before the engine), metered on a small copy, then developed."""
    rep = Report()
    t0 = time.perf_counter()

    def tick(name):
        nonlocal t0
        t = time.perf_counter()
        rep.times[name] = round((t - t0) * 1000)
        t0 = t

    if shot.glass and stock.type == 'mono':
        stock = glass_stage.grade(stock, shot.glass)
    stock = compile_stock(stock)
    h0, w0 = srgb8.shape[:2]
    short = stock.scan_px
    s = short / min(h0, w0)
    w, h = round(w0 * s), round(h0 * s)
    src = srgb8 if (w, h) == (w0, h0) else resize(srgb8, w, h)
    lin = srgb_to_lin(src.astype(np.float32) / 255)
    tick('load')
    meter = measure(lin, stock, shot, proxy or PROXY)
    tick('meter')
    out = chain(lin, stock, shot, seed, meter, rep, tick)
    if out_short and out_short != short:
        f = out_short / short
        out = resize(out, round(w * f), round(h * f))
    u = ops.noise(out.shape[0], out.shape[1], seed, 3)[..., :3]
    dither = (u * 64) - np.floor(u * 64)
    srgb = np.clip(np.floor(lin_to_srgb(out) * 255 + dither), 0, 255).astype(np.uint8)
    rep.meter = meter
    tick('scan')
    return srgb, rep


def measure(lin, stock, shot, proxy=PROXY):
    """The engine's whole-frame numbers (undo_phone's middle, the lens's
    average light for glare, the scanner's white), from the chain run on a
    copy shrunk by a whole factor to about PROXY px, without grain."""
    f = max(1, min(lin.shape[:2]) // proxy)
    meter = {}
    chain(ops.down(lin, f), stock, shot, 0, meter, Report(), None, with_grain=False)
    return meter


def chain(lin, stock, shot, seed, meter, rep, tick=None, with_grain=True):
    """Every stage, on linear light of any size (the scan or the meter copy)."""
    tick = tick or (lambda name: None)
    cam = stock.camera
    h, w = lin.shape[:2]
    short = min(h, w)
    px_mm = short / stock.frame_mm          # pixels per mm of film
    px_um = 1000 / px_mm
    lin = undo_phone(lin, shot, short, meter)
    tick('undo_phone')
    lin = light_cast(lin, shot, stock, rep)
    if shot.glass:
        lin = glass_stage.apply(lin, shot.glass, stock, short, rep)
    lin, r2 = lens(lin, cam, stock, px_mm, meter)
    tick('lens')
    err = exposure(cam, stock, shot, rep)
    lin = lin * np.float32(2 ** (err + getattr(rep, 'glass_factor', 0.0)))
    lin = halation(lin, stock, px_mm)
    tick('halation')
    lin = sharpness(lin, stock, cam, px_mm, r2)
    tick('sharpness')
    x = layer_exposure(lin, stock)
    dens = develop(x, stock, seed, px_um, with_grain)
    tick('emulsion')
    d = view(dens, stock, err, rep)
    tick('print')
    out = scan(d, stock, rep.black, meter=meter)
    if shot.glass and stock.type == 'mono':
        out = glass_stage.tone(out, shot.glass)
    return out
