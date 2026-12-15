"""Film Lab: render the samples through Film Engine 2.
  python3 run.py [--stocks a,b] [--only 01,05] [--out out_new]
"""
import argparse
import glob
import json
import os
import time
from multiprocessing import Pool

import numpy as np
from PIL import Image

from fe2.engine import Shot, render
from fe2.stocks import STOCKS

HERE = os.path.dirname(os.path.abspath(__file__))


def job(a):
    path, key, sid, out, meta = a
    src = np.asarray(Image.open(path).convert('RGB'))
    shot = Shot(ev=meta['ev'], light=meta['light'], source=meta['source'])
    t = time.perf_counter()
    img, rep = render(src, STOCKS[sid], shot, seed=int(key) * 31 + 7)
    Image.fromarray(img).save(f'{out}/{key}_{sid}.jpg', quality=95, subsampling=0)
    return f'{key} {sid} {img.shape[1]}x{img.shape[0]} {time.perf_counter() - t:.1f}s ' \
           f'exp {rep.exposure:+.1f} lab {getattr(rep, "lab_lift", 0):+.1f} {rep.times}'


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    ap.add_argument('--stocks', default=','.join(STOCKS))
    ap.add_argument('--only', default='')
    ap.add_argument('--out', default=f'{HERE}/out_new')
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    scenes = json.load(open(f'{HERE}/scenes.json'))
    jobs = []
    for p in sorted(glob.glob(f'{HERE}/samples/*.jpg')):
        key = os.path.basename(p)[:2]
        if a.only and key not in a.only.split(','):
            continue
        for sid in a.stocks.split(','):
            jobs.append((p, key, sid, a.out, scenes[key]))
    with Pool(4) as pool:
        for line in pool.imap_unordered(job, jobs):
            print(line, flush=True)
