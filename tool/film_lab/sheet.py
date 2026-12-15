"""Contact sheets: the original, the current engine and Film Engine 2.
  python3 sheet.py 12 [--stocks a,b] [--cur] [--w 480] [--out file.jpg]   one photo, every stock
  python3 sheet.py --stock soft400 --photos 12,07,18                     one stock: original / now / new
"""
import argparse
import glob
import os

from PIL import Image, ImageDraw, ImageFont

from fe2.stocks import STOCKS

HERE = os.path.dirname(os.path.abspath(__file__))


def font(size):
    for f in ('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '/usr/share/fonts/dejavu/DejaVuSans.ttf'):
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return ImageFont.load_default()


def tile(path, w, label, f):
    im = Image.open(path).convert('RGB')
    im = im.resize((w, round(im.height * w / im.width)), Image.LANCZOS)
    out = Image.new('RGB', (w, im.height + 26), (24, 24, 24))
    out.paste(im, (0, 26))
    ImageDraw.Draw(out).text((6, 4), label, fill=(230, 230, 230), font=f)
    return out


def sheet(key, stocks, cur, w, cols):
    f = font(15)
    src = glob.glob(f'{HERE}/samples/{key}_*')[0]
    tiles = [tile(src, w, f'{key} original', f)]
    for sid in stocks:
        if cur and os.path.exists(f'{HERE}/out_current/{key}_{sid}.jpg'):
            tiles.append(tile(f'{HERE}/out_current/{key}_{sid}.jpg', w, f'{STOCKS[sid].name}: now', f))
        tiles.append(tile(f'{HERE}/out_new/{key}_{sid}.jpg', w, f'{STOCKS[sid].name}' + (': new' if cur else ''), f))
    rows = [tiles[i:i + cols] for i in range(0, len(tiles), cols)]
    hs = [max(t.height for t in r) for r in rows]
    out = Image.new('RGB', (cols * w + (cols - 1) * 6, sum(hs) + 6 * (len(rows) - 1)), (12, 12, 12))
    y = 0
    for r, h in zip(rows, hs):
        for i, t in enumerate(r):
            out.paste(t, (i * (w + 6), y))
        y += h + 6
    return out


def stock_sheet(sid, keys, w):
    """Rows of photos; columns original, current engine, Film Engine 2."""
    f = font(15)
    rows = []
    for key in keys:
        src = glob.glob(f'{HERE}/samples/{key}_*')[0]
        r = [tile(src, w, f'{key} phone', f)]
        cur = f'{HERE}/out_current/{key}_{sid}.jpg'
        if os.path.exists(cur):
            r.append(tile(cur, w, f'{STOCKS[sid].name}: now', f))
        r.append(tile(f'{HERE}/out_new/{key}_{sid}.jpg', w, f'{STOCKS[sid].name}: new engine', f))
        rows.append(r)
    cols = max(len(r) for r in rows)
    hs = [max(t.height for t in r) for r in rows]
    out = Image.new('RGB', (cols * w + (cols - 1) * 6, sum(hs) + 6 * (len(rows) - 1)), (12, 12, 12))
    y = 0
    for r, h in zip(rows, hs):
        for i, t in enumerate(r):
            out.paste(t, (i * (w + 6), y))
        y += h + 6
    return out


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('key', nargs='?')
    ap.add_argument('--stock')
    ap.add_argument('--photos', default='12,07,18,15,10,13')
    ap.add_argument('--stocks', default=','.join(STOCKS))
    ap.add_argument('--cur', action='store_true')
    ap.add_argument('--w', type=int, default=480)
    ap.add_argument('--cols', type=int, default=3)
    ap.add_argument('--out')
    a = ap.parse_args()
    out = a.out or f'{HERE}/out_sheets/{a.stock or a.key}.jpg'
    os.makedirs(os.path.dirname(out), exist_ok=True)
    if a.stock:
        img = stock_sheet(a.stock, a.photos.split(','), a.w)
    else:
        img = sheet(a.key, a.stocks.split(','), a.cur, a.w, a.cols)
    img.save(out, quality=88)
    print(out)
