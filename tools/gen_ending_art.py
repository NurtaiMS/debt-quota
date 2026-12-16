"""Пиксель-арт финала «от первого лица» (герой лежит на платформе портала и смотрит в небо).
Сетка 320x180 (в игре x4 = 1280x720).

  Sprites/Ending/sky_pov.png      — небо: зенит -> светлый край (упорядоченный дизеринг),
                                    солнце справа вверху с ореолом
  Sprites/Ending/cloud_far_N.png  — дальние облака (мелкие, бледные)
  Sprites/Ending/cloud_N.png      — ближние облака (крупные, объёмные: свет сверху-справа)

Движение (дрейф облаков, покачивание, блик солнца) — в ending_cutscene.gd (SkyPOV).
Запуск: python tools/gen_ending_art.py
"""
import math
import random
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sprites" / "Ending"
W, H = 320, 180
CLEAR = (0, 0, 0, 0)
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

SKY = [(0.00, (34, 78, 176)), (0.35, (58, 116, 214)), (0.70, (110, 168, 238)), (1.00, (178, 214, 248))]
SUN = (262, 30, 13)
SUN_CORE = (255, 253, 236)
SUN_RIM = (255, 240, 190)

CLOUD = [(255, 255, 255), (238, 245, 253), (214, 228, 247), (186, 206, 238), (160, 184, 226)]
CLOUD_FAR = [(226, 238, 252), (206, 224, 248), (182, 206, 242)]



def _grad(stops, t):
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            k = (t - t0) / max(1e-6, t1 - t0)
            return tuple(int(round(c0[i] + (c1[i] - c0[i]) * k)) for i in range(3))
    return stops[-1][1]


def _dither(stops, t, x, y, levels=12):
    f = t * levels
    lo = math.floor(f)
    if f - lo > (BAYER[y % 4][x % 4] + 0.5) / 16:
        lo += 1
    return _grad(stops, min(1.0, lo / levels))


def _mix(a, b, k):
    return tuple(int(round(a[i] + (b[i] - a[i]) * k)) for i in range(3))


def sky() -> Image.Image:
    im = Image.new("RGBA", (W, H))
    px = im.load()
    sx, sy, r = SUN
    for y in range(H):
        for x in range(W):
            # Взгляд вверх: темнее в зените (сверху слева), светлее к краю (вниз) и к солнцу.
            t = y / H * 0.85 + x / W * 0.15
            d = math.hypot(x - sx, y - sy)
            t = min(1.0, t + max(0.0, 1.0 - d / 150.0) * 0.55)
            px[x, y] = _dither(SKY, t, x, y) + (255,)
    # Солнце: ядро, обод, ореол из колец с дизерингом.
    for y in range(sy - 60, sy + 61):
        for x in range(sx - 60, sx + 61):
            if not (0 <= x < W and 0 <= y < H):
                continue
            d = math.hypot(x - sx, y - sy)
            if d <= r - 3:
                px[x, y] = SUN_CORE + (255,)
            elif d <= r:
                px[x, y] = SUN_RIM + (255,)
            elif d <= 56:
                k = (1.0 - (d - r) / (56 - r)) ** 2
                if k * 16 > BAYER[y % 4][x % 4] + 0.5:
                    c = px[x, y]
                    px[x, y] = _mix(c, (255, 246, 214), 0.35 + 0.3 * k) + (255,)
    return im


def _cloud(seed: int, w: int, h: int, palette, far=False) -> Image.Image:
    """Кучевое облако: широкое тело + «шапки»-клубы разного размера сверху, низ слегка выпуклый.
    Свет сверху-справа: у каждого клуба своя объёмная заливка, по стыкам клубов — тёмные
    складки, по верхнему краю — светлый ободок, по нижнему — тень."""
    rnd = random.Random(seed)
    base = h - 2
    puffs = [(w * 0.5, base - h * 0.18, w * 0.46, h * 0.2)]        # тело: (cx, cy, rx, ry)
    n = rnd.randint(3, 5)
    for i in range(n):
        cx = w * (0.18 + 0.64 * i / max(1, n - 1)) + rnd.uniform(-w * 0.05, w * 0.05)
        mid = 1.0 - abs(i - (n - 1) / 2) / max(1, (n - 1) / 2)
        r = h * (0.24 + 0.24 * mid) * rnd.uniform(0.85, 1.1)
        cy = base - h * 0.22 - r * 0.7
        puffs.append((cx, cy, r, r))
    owner = {}
    for y in range(h):
        for x in range(w):
            if y > base - abs(x - w / 2) / w * 3:
                continue
            best = None
            for i, (cx, cy, rx, ry) in enumerate(puffs):
                d = math.hypot((x - cx) / rx, (y - cy) / ry)
                if d <= 1.0 and (best is None or d - (0.15 if i else 0) < best[0]):
                    best = (d - (0.15 if i else 0), i)
            if best is not None:
                owner[(x, y)] = best[1]
    im = Image.new("RGBA", (w, h), CLEAR)
    px = im.load()
    last = len(palette) - 1
    for (x, y), i in owner.items():
        cx, cy, rx, ry = puffs[i]
        nx, ny = (x - cx) / rx, (y - cy) / ry
        light = nx * 0.5 - ny * 0.9 - (0.35 if i == 0 else 0.0)
        t = (1.0 - (light + 1.2) / 2.4) * last
        lo = int(t)
        if t - lo > (BAYER[y % 4][x % 4] + 0.5) / 16:
            lo += 1
        lo = max(0, min(last, lo))
        up = owner.get((x, y - 1))
        if up is None:
            lo = 0 if nx > -0.4 else min(lo, 1)                      # светлый верхний ободок
        elif up != i and i != 0 and not far:
            lo = min(last, lo + 2)                                    # складка между клубами
        if (x, y + 1) not in owner:
            lo = last                                                 # тень по низу
        px[x, y] = palette[lo] + (225 if far else 255,)
    return im


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    sky().save(OUT / "sky_pov.png")
    for i, (w, h) in enumerate(((92, 40), (70, 32), (116, 48), (80, 36))):
        _cloud(10 + i, w, h, CLOUD).save(OUT / f"cloud_{i}.png")
    for i, (w, h) in enumerate(((44, 16), (36, 14), (52, 18))):
        _cloud(50 + i, w, h, CLOUD_FAR, far=True).save(OUT / f"cloud_far_{i}.png")
    print("saved to", OUT)


if __name__ == "__main__":
    main()
