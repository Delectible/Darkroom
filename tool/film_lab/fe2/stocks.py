"""Film Engine 2 mock-up: cameras and stocks as data (brand-free names)."""
from dataclasses import replace

from .engine import Camera, Stock

SLR = Camera('35 mm SLR', mode='auto', aperture=2.0, slowest=1 / 30, fastest=1 / 1000, smallest=16,
             bias=0.33, lens_f50=45, lens_f50_edge=30, vignette=0.35, glare=0.006, glow=0.008)
SLR_SLIDE = replace(SLR, bias=0.0)
DISPOSABLE = Camera('Single-use', mode='fixed', aperture=10.0, slowest=1 / 125, bias=0.0,
                    lens_f50=16, lens_f50_edge=5, vignette=2.0, glare=0.022, glow=0.02, glow_mm=0.8,
                    lateral_ca=0.0015, distortion=0.02)
INSTANT = Camera('Instant', mode='auto', aperture=14.6, slowest=1 / 4, fastest=1 / 200, smallest=42,
                 bias=0.0, lens_f50=6, lens_f50_edge=4, vignette=1.2, glare=0.02, glow=0.015, glow_mm=2.0)

# Starting layer crosstalk (spectral overlap; the stock compiler fits it):
# rows are the red, green and blue layers, columns the light they see.
NARROW = ((0.95, 0.04, 0.01), (0.04, 0.92, 0.04), (0.0, 0.05, 0.95))
MEDIUM = ((0.93, 0.05, 0.02), (0.05, 0.90, 0.05), (0.0, 0.06, 0.94))
BROAD = ((0.91, 0.07, 0.02), (0.06, 0.88, 0.06), (0.0, 0.07, 0.93))

STOCKS = {
    'sunny100': Stock(
        'Sunny 100', 'negative', 100, SLR,
        matrix=NARROW,
        saturation=1.28, hues={'clear sky': 3, 'blue sky': 3},
        gamma=(0.64, 0.62, 0.62), toe=(-1.38, -1.38, -1.36), toe_soft=0.22, shoulder=(1.8, 1.8, 1.8),
        dmin=(0.22, 0.62, 0.90), rms=2.275, grain_um=(9.8, 5.6), f50=(55, 70, 75), adjacency=0.15,
        halation=(0.02, 0.006, 0.0), paper_gamma=(2.6, 2.57, 2.53)),
    'soft400': Stock(
        'Soft 400', 'negative', 400, SLR,
        matrix=BROAD,
        saturation=0.84,
        hues={'light skin': 4, 'dark skin': 3, 'clear sky': -6, 'blue sky': -5, 'foliage': -3},
        gamma=(0.58, 0.58, 0.57), toe=(-1.5, -1.5, -1.48), toe_soft=0.26,
        shoulder=(2.0, 2.0, 2.0), rms=4.55, grain_um=(14.0, 7.7), f50=(42, 52, 58), adjacency=0.12,
        halation=(0.015, 0.005, 0.0), paper_gamma=(1.95, 1.95, 1.92), paper_toe=0.24,
        tint=(-0.008, 0.0, 0.012), scan_black=0.014),
    'summer200': Stock(
        'Summer 200', 'negative', 200, SLR,
        matrix=MEDIUM,
        saturation=1.02, hues={'light skin': 6, 'dark skin': 4, 'clear sky': -4},
        gamma=(0.64, 0.62, 0.58), toe=(-1.38, -1.38, -1.33), toe_soft=0.22, rms=2.6,
        grain_um=(11.2, 6.3), f50=(38, 48, 52), halation=(0.05, 0.016, 0.0),
        paper_gamma=(2.38, 2.35, 2.35), tint=(-0.05, -0.01, 0.09), lab_colour=0.5),
    'neon800t': Stock(
        'Neon 800T', 'negative', 800, SLR, balance='tungsten',
        matrix=MEDIUM,
        saturation=0.92, hues={'clear sky': -8, 'blue sky': -8, 'bluish green': 5},
        gamma=(0.6, 0.6, 0.6), toe=(-1.4, -1.4, -1.4), toe_soft=0.24, rms=7.15, grain_um=(14.4, 7.2),
        grain_layers=(1.0, 1.0, 1.8), f50=(35, 45, 40), adjacency=0.0,
        halation=(1.5, 0.25, 0.0), halation_um=130.0,
        halation_all=0.5, halation_reach=(0.87, 2.2, 5.0), paper_gamma=(2.3, 2.3, 2.35), lab_cool=0.6),
    'postcard50': Stock(
        'Postcard 50', 'slide', 50, SLR_SLIDE,
        matrix=NARROW,
        saturation=1.30, hues={},
        gamma=(1.9, 1.9, 1.9), toe=(-1.16, -1.16, -1.15), toe_soft=0.14,
        shoulder=(0.5, 0.5, 0.49), shoulder_soft=0.13, dmin=(0.15, 0.15, 0.18), dmax=(3.3, 3.3, 3.27),
        rms=4.55, grain_um=(9.8, 5.6), f50=(60, 75, 80), adjacency=0.22, halation=(0.012, 0.004, 0.0),
        lab_exposure=0.35, lab_colour=0.45, black_tint=0.5, scan_white=0.0,
        dyes=((1.0, 0.08, 0.02), (0.12, 1.0, 0.10), (0.05, 0.22, 1.0)), scan_sharpen=0.2),
    'noir400': Stock(
        'Noir 400', 'mono', 400, SLR, mono_weights=(0.28, 0.56, 0.16),
        gamma=(0.66,), toe=(-1.45,), toe_soft=0.3, shoulder=(2.0,), dmin=(0.28,), rms=9.75,
        grain_um=(15.6, 7.8), fast_share=0.6, clump=0.12, f50=(55,), adjacency=0.18, halation=(0.012,),
        paper_gamma=(2.7,), lab_exposure=0.85),
    'instant': Stock(
        'Instant Square', 'instant', 640, INSTANT, frame_mm=79.0, scan_px=1600,
        matrix=BROAD, saturation=0.86,
        hues={'light skin': 4, 'clear sky': -6, 'foliage': -6, 'bright foliage': -6},
        gamma=(1.15, 1.15, 1.05), toe=(-0.77, -0.77, -0.77), toe_soft=0.25,
        shoulder=(0.647, 0.647, 0.554), shoulder_soft=0.28, dmin=(0.07, 0.11, 0.15), dmax=(1.72, 1.70, 1.63),
        rms=11.7, grain_um=(14.0, 7.0), clump=0.0, mottle=0.008, f50=(9, 9, 8), adjacency=0.0, halation=(0, 0, 0),
        lab_exposure=0.3, lab_colour=0.3, scan_black=0.012, black_tint=1.0, scan_white=0.0,
        dyes=((1.0, 0.15, 0.05), (0.18, 1.0, 0.15), (0.08, 0.28, 1.0)), scan_sharpen=0.0),
    'snapshot27': Stock(
        'Snapshot 27', 'negative', 400, DISPOSABLE, scan_px=1500,
        matrix=MEDIUM,
        saturation=1.12, hues={'foliage': -7, 'bright foliage': -9, 'green': -5, 'clear sky': 4, 'blue sky': 3},
        gamma=(0.62, 0.63, 0.60), toe=(-1.38, -1.38, -1.38), toe_soft=0.22, rms=4.5, grain_um=(15.4, 8.4),
        clump=0.0, f50=(38, 48, 52), halation=(0.05, 0.016, 0.0), paper_gamma=(2.62, 2.58, 2.54),
        scan_sharpen=0.45, tint=(-0.012, 0.0, 0.03)),  # consumer 400 on a lab scan: lime greens, creamy whites
}
