"""The engine's image operations, defined so the app's GPU shaders and its
Dart CPU engine can do exactly the same thing (lib/core/processing/fe2/).

- blur: a Gaussian with radius ceil(3 sigma) and edge clamp. A wide one
  (sigma >= 6 px) runs on a copy shrunk by a power of two F (a box average
  of F x F pixels, edges clamped), blurred by sigma / F (>= 3) and read back
  bilinearly: what a GPU does cheaply, and what the app's CPU engine copies.
- noise: one 1024 x 1024 tile of four independent standard normals per
  pixel from an integer hash (no sequential random numbers), read with a
  per-shot offset. Bit-identical in Python, Dart and on the GPU.
- remap: bilinear, edge clamp.
"""
from __future__ import annotations

import math

import cv2
import numpy as np

TILE = 1024
MAX_F = 16


def factor(sigma):
    """Shrink factor for a blur of [sigma] px: a power of two, sigma / F >= 3."""
    f = 1
    while sigma / (2 * f) >= 3 and f < MAX_F:
        f *= 2
    return f


def radius(sigma):
    return int(math.ceil(3 * sigma))


def kernel(sigma, r):
    i = np.arange(-r, r + 1, dtype=np.float64)
    k = np.exp(-i * i / (2 * sigma * sigma))
    return (k / k.sum()).astype(np.float32)


def gauss(img, sigma, r=None):
    """Separable Gaussian, edge clamp. img HxW or HxWxC; sigma a number or one
    per channel (all channels then share the radius of the widest)."""
    if img.ndim == 3 and not np.isscalar(sigma):
        r = r if r is not None else radius(max(sigma))
        return np.stack([gauss(img[..., c], s, r) for c, s in enumerate(sigma)], -1)
    if sigma < 0.25:
        return img
    r = r if r is not None else radius(sigma)
    k = kernel(sigma, r)
    return cv2.sepFilter2D(img, -1, k, k, borderType=cv2.BORDER_REPLICATE)


def down(img, f):
    """Box average of f x f pixels; the last row/column of blocks reads the
    edge pixels again (clamp)."""
    if f == 1:
        return img
    h, w = img.shape[:2]
    hl, wl = -(-h // f), -(-w // f)
    pad = ((0, hl * f - h), (0, wl * f - w)) + ((0, 0),) * (img.ndim - 2)
    p = np.pad(img, pad, mode='edge')
    return p.reshape((hl, f, wl, f) + img.shape[2:]).mean(axis=(1, 3), dtype=np.float32)


def up(low, f, w, h):
    """Bilinear read of a shrunk image at every full-size pixel centre."""
    if f == 1:
        return low
    hl, wl = low.shape[:2]
    u = np.clip((np.arange(w, dtype=np.float32) + 0.5) / f - 0.5, 0, wl - 1)
    v = np.clip((np.arange(h, dtype=np.float32) + 0.5) / f - 0.5, 0, hl - 1)
    x0 = np.minimum(np.floor(u).astype(np.int32), wl - 2) if wl > 1 else np.zeros(w, np.int32)
    y0 = np.minimum(np.floor(v).astype(np.int32), hl - 2) if hl > 1 else np.zeros(h, np.int32)
    x1, y1 = np.minimum(x0 + 1, wl - 1), np.minimum(y0 + 1, hl - 1)
    fx, fy = u - x0, v - y0
    if low.ndim == 3:
        fx, fy = fx[:, None], fy[:, None, None]
    else:
        fy = fy[:, None]
    top = low[y0][:, x0] * (1 - fx) + low[y0][:, x1] * fx
    bot = low[y1][:, x0] * (1 - fx) + low[y1][:, x1] * fx
    return (top * (1 - fy) + bot * fy).astype(np.float32)


def blur(img, sigma):
    """The engine's blur (see the module doc)."""
    if sigma < 0.25:
        return img
    f = factor(sigma)
    if f == 1:
        return gauss(img, sigma)
    h, w = img.shape[:2]
    return up(gauss(down(img, f), sigma / f), f, w, h)


def remap(ch, mx, my):
    """Bilinear sample of one channel at (mx, my), edge clamp."""
    h, w = ch.shape
    x = np.clip(mx, 0, w - 1)
    y = np.clip(my, 0, h - 1)
    x0 = np.minimum(np.floor(x).astype(np.int32), w - 2)
    y0 = np.minimum(np.floor(y).astype(np.int32), h - 2)
    fx, fy = x - x0, y - y0
    a = ch[y0, x0] * (1 - fx) + ch[y0, x0 + 1] * fx
    b = ch[y0 + 1, x0] * (1 - fx) + ch[y0 + 1, x0 + 1] * fx
    return (a * (1 - fy) + b * fy).astype(np.float32)


# --------------------------------------------------------------------------
# noise

def _hash(x):
    """lowbias32 (Chris Wellons): uint32 -> uint32."""
    x = x.astype(np.uint32)
    x ^= x >> np.uint32(16)
    x *= np.uint32(0x7feb352d)
    x ^= x >> np.uint32(15)
    x *= np.uint32(0x846ca68b)
    x ^= x >> np.uint32(16)
    return x


def tile():
    """TILE x TILE x 4 standard normals (float32), from Box-Muller on hashed
    counters. Cached."""
    global _TILE
    if _TILE is None:
        n = TILE * TILE * 2
        i = np.arange(n, dtype=np.uint32)
        a = (_hash(i * np.uint32(2)) >> np.uint32(8)).astype(np.float64)
        b = (_hash(i * np.uint32(2) + np.uint32(1)) >> np.uint32(8)).astype(np.float64)
        u1 = (a + 0.5) / 16777216.0
        u2 = b / 16777216.0
        r = np.sqrt(-2.0 * np.log(u1))
        z = np.stack([r * np.cos(2 * math.pi * u2), r * np.sin(2 * math.pi * u2)], -1)
        _TILE = z.reshape(TILE, TILE, 4).astype(np.float32)
    return _TILE


_TILE = None


def offset(seed, k):
    """Where field k of shot [seed] starts in the tile (x, y)."""
    h = int(_hash(np.array([(seed * 4 + k) & 0xffffffff], np.uint32))[0])
    return h & (TILE - 1), (h >> 10) & (TILE - 1)


def noise(h, w, seed, k):
    """H x W x 4 normals: the tile read from field k's offset, wrapping."""
    ox, oy = offset(seed, k)
    t = tile()
    ys = (np.arange(h) + oy) & (TILE - 1)
    xs = (np.arange(w) + ox) & (TILE - 1)
    return t[ys][:, xs]


def noise_std(sigma):
    """Standard deviation of unit white noise after gauss(sigma)."""
    if sigma < 0.25:
        return 1.0
    k = kernel(sigma, radius(sigma)).astype(np.float64)
    return float((k * k).sum())
