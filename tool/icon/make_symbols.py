"""The rabbit as custom SF Symbols for the iPhone lock screen / Control
Center button (controls draw only symbols, not the PNG glyphs): Rabbit-classic
(its X eyes) and Rabbit-eyeless, from make_icons.py's geometry (ears as
capsules, the head an ellipse, the eyes cut out). Writes
ios/DarkroomWidgets/Assets.xcassets/Rabbit-<look>.symbolset.

Run from the repo root: python3 tool/icon/make_symbols.py
"""
import json
import math
import os

S = 0.70                       # design units (192 grid) -> glyph units
X0, Y0 = 52, 158               # the glyph box's left and bottom
# The template: three masters (Ultralight, Regular, Black; the rabbit is the
# same in each), small scale, as SF Symbols exports them. The system asks a
# control's symbol for other weights and scales than the app does: with a
# Regular-M master alone (2.5.4 to 2.5.11) the lock screen / Control Center
# button was blank (seen on a simulator), with these three it draws.
CAP, BASE = 76.0, 146.0        # the Small row's cap line and baseline
MASTERS = (('Ultralight', 265.0), ('Regular', 465.0), ('Black', 665.0))  # name, centre x
MARGIN = 7.75


def P(x, y):
    return (x - X0) * S, (y - Y0) * S


def _area(pts):
    return sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in zip(pts, pts[1:] + pts[:1])) / 2


def _path(pts, hole=False):
    """A closed polygon, wound one way for shapes and the other for holes
    (so ears and head add up, and the eyes cut through)."""
    pts = [P(*p) for p in pts]
    if (_area(pts) > 0) == hole:
        pts.reverse()
    return pts


def capsule(a, b, w, n=16):
    r = w / 2
    ang = math.atan2(b[1] - a[1], b[0] - a[0])
    pts = []
    for c, start in ((b, ang - math.pi / 2), (a, ang + math.pi / 2)):
        for k in range(n + 1):
            t = start + math.pi * k / n
            pts.append((c[0] + r * math.cos(t), c[1] + r * math.sin(t)))
    return _path(pts)


def ellipse(cx, cy, rx, ry, n=64):
    return _path([(cx + rx * math.cos(2 * math.pi * k / n), cy + ry * math.sin(2 * math.pi * k / n)) for k in range(n)])


def x_hole(cx, cy, arm=9.5, t=2.9):
    plus = [(t, t), (t, arm), (-t, arm), (-t, t), (-arm, t), (-arm, -t), (-t, -t), (-t, -arm), (t, -arm), (t, -t),
            (arm, -t), (arm, t)]
    c = math.cos(math.pi / 4)
    return _path([(cx + (x - y) * c, cy + (x + y) * c) for x, y in plus], hole=True)


def glyph(eyes):
    d = [capsule((80, 96), (70, 40), 22),            # straight ear
         capsule((110, 92), (120, 48), 22),          # folded ear
         capsule((120, 48), (146, 60), 22),
         ellipse(94, 122, 42, 36)]                   # head
    if eyes:
        d += [x_hole(80, 118), x_hole(108, 118)]
    return d


def svg(eyes):
    polys = glyph(eyes)
    xs = [x for poly in polys for x, _ in poly]
    ys = [y for poly in polys for _, y in poly]
    k = (BASE - CAP) / (max(ys) - min(ys))        # cap line to baseline, as SwiftDraw fits one
    half = (max(xs) - min(xs)) * k / 2
    mid = (max(xs) + min(xs)) / 2

    def d(cx):
        return ' '.join('M' + ' L'.join(f'{cx + (x - mid) * k:.3f},{CAP + (y - min(ys)) * k:.3f}' for x, y in poly) + ' Z'
                        for poly in polys)

    margins = ''.join(
        f'<path id="left-margin-{name}-S" d="M{cx - half - MARGIN:.3f},56 l0,110"/>\n'
        f'<path id="right-margin-{name}-S" d="M{cx + half + MARGIN:.3f},56 l0,110"/>\n' for name, cx in MASTERS)
    symbols = ''.join(f'<g id="{name}-S" transform="translate(0,0)">\n<path d="{d(cx)}"/>\n</g>\n' for name, cx in MASTERS)
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg height="600" width="800" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
<g id="Notes" font-family="LucidaGrande, 'Lucida Grande', sans-serif" font-size="13" font-weight="500">
<rect fill="white" height="600.0" width="800.0" x="0.0" y="0.0"/>
<g font-size="13" font-weight="500">
<text x="18.0" y="176.0">Small</text>
<text x="18.0" y="376.0">Medium</text>
<text x="18.0" y="576.0">Large</text>
</g>
<g font-size="9" font-weight="300">
<text x="250.0" y="30.0">Ultralight</text>
<text x="450.0" y="30.0">Regular</text>
<text x="650.0" y="30.0">Black</text>
<text id="template-version" fill="#505050" text-anchor="end" x="785.0" y="575.0">Template v.3.0</text>
</g>
</g>
<g id="Guides" stroke="rgb(39, 170, 225)" stroke-width="0.5">
<path id="Capline-S" d="M18,{CAP:g} l800,0"/>
<path id="H-reference" d="M85,145.755 L87.685,145.755 L113.369,79.287 L114.052,79.287 L114.052,76 L112.148,76 L85,145.755 Z M95.693,121.536 L130.996,121.536 L130.263,119.313 L96.474,119.313 L95.693,121.536 Z M139.15,145.755 L141.787,145.755 L114.638,76 L113.466,76 L113.466,79.287 L139.15,145.755 Z" stroke="none" transform="translate(0,0)"/>
<path id="Baseline-S" d="M18,{BASE:g} l800,0"/>
{margins}<path id="Capline-M" d="M18,276 l800,0"/>
<path id="Baseline-M" d="M18,346 l800,0"/>
<path id="Capline-L" d="M18,476 l800,0"/>
<path id="Baseline-L" d="M18,546 l800,0"/>
</g>
<g id="Symbols">
{symbols}</g>
</svg>
'''


# In the widgets' catalog and the app's: the control's symbol is drawn by
# the system, which may look for it in the app's bundle (only in the
# widgets', the lock screen button stayed blank).
for root in [os.path.join(os.path.dirname(__file__), '..', '..', 'ios', x, 'Assets.xcassets') for x in ('DarkroomWidgets', 'Runner')]:
  for name, eyes in (('classic', True), ('eyeless', False)):
      d = os.path.join(root, f'Rabbit-{name}.symbolset')
      os.makedirs(d, exist_ok=True)
      with open(os.path.join(d, f'Rabbit-{name}.svg'), 'w') as f:
          f.write(svg(eyes))
      with open(os.path.join(d, 'Contents.json'), 'w') as f:
          json.dump({'info': {'author': 'xcode', 'version': 1},
                       # (drawn as a template, one colour: without it the
                       # control's button showed blank, Crunchy Bagel's
                       # working Control Center symbols carry it)
                       'properties': {'symbol-rendering-intent': 'template'},
                     'symbols': [{'filename': f'Rabbit-{name}.svg', 'idiom': 'universal'}]}, f, indent=2)
print('written')
