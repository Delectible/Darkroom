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

S = 0.70                       # design units (192 grid) -> symbol units
X0, Y0 = 52, 158               # the glyph box's left and bottom
LEFT, BASE = 1391.0, 1126.0    # template: Regular-M origin


def P(x, y):
    return (x - X0) * S, (y - Y0) * S + 10


def _area(pts):
    return sum(x0 * y1 - x1 * y0 for (x0, y0), (x1, y1) in zip(pts, pts[1:] + pts[:1])) / 2


def _path(pts, hole=False):
    """A closed polygon, wound one way for shapes and the other for holes
    (so ears and head add up, and the eyes cut through)."""
    pts = [P(*p) for p in pts]
    if (_area(pts) > 0) == hole:
        pts.reverse()
    return 'M' + 'L'.join(f'{x:.2f} {y:.2f}' for x, y in pts) + 'Z'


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
    return ''.join(d)


def svg(eyes):
    width = (157 - X0) * S
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="3300" height="2200">
<!--glyph: "", point size: 100.0, font version: "", template writer version: "138.0.0"-->
<g id="Notes">
<rect height="2200" id="artboard" style="fill:white;opacity:1" width="3300" x="0" y="0"/>
<text id="template-version" style="stroke:none;fill:black;font-family:sans-serif;font-size:13;" transform="matrix(1 0 0 1 2952.81 1933)">Template v.3.0</text>
</g>
<g id="Guides">
<line id="Baseline-S" x1="263" x2="3036" y1="696" y2="696" stroke="#27AAE1" stroke-width="0.5"/>
<line id="Capline-S" x1="263" x2="3036" y1="625.541" y2="625.541" stroke="#27AAE1" stroke-width="0.5"/>
<line id="Baseline-M" x1="263" x2="3036" y1="1126" y2="1126" stroke="#27AAE1" stroke-width="0.5"/>
<line id="Capline-M" x1="263" x2="3036" y1="1055.54" y2="1055.54" stroke="#27AAE1" stroke-width="0.5"/>
<line id="Baseline-L" x1="263" x2="3036" y1="1556" y2="1556" stroke="#27AAE1" stroke-width="0.5"/>
<line id="Capline-L" x1="263" x2="3036" y1="1485.54" y2="1485.54" stroke="#27AAE1" stroke-width="0.5"/>
<line id="left-margin-Regular-M" x1="{LEFT:.2f}" x2="{LEFT:.2f}" y1="1030.79" y2="1150.12" stroke="#00AEEF" stroke-width="0.5"/>
<line id="right-margin-Regular-M" x1="{LEFT + width:.2f}" x2="{LEFT + width:.2f}" y1="1030.79" y2="1150.12" stroke="#00AEEF" stroke-width="0.5"/>
</g>
<g id="Symbols">
<g id="Regular-M" transform="matrix(1 0 0 1 {LEFT:.2f} {BASE:.2f})">
<path d="{glyph(eyes)}"/>
</g>
</g>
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
