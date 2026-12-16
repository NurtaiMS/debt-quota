"""Пиксель-арт фона главного меню: закат над островом. Сетка 640x360 (в игре x2).

  Sprites/Menu/sky.png        — небо (полосы заката с дизерингом) и солнце с прорезями
  Sprites/Menu/mountains.png  — дальний хребет (подсвечен закатом)
  Sprites/Menu/hills.png      — ближние холмы
  Sprites/Menu/sea.png        — море до низа экрана, дорожка солнца
  Sprites/Menu/island.png     — остров слева: обрыв, сосны, каменный портал; справа пирс и лодка
  Sprites/Menu/cloud_0..3.png — облака (плывут в коде)
  Sprites/Menu/boat.png       — лодка у пирса (покачивается в коде)
  Sprites/Menu/hero_tiny.png  — крошечный герой: телепортируется на платформе портала
  Sprites/Menu/title.png      — логотип SUNSTONE (шрифт игры, «O» — солнечный камень; в игре x2)

Слои рисуются как есть друг на друга; движение (облака, блики, параллакс) — в main_menu.gd.
Запуск: python tools/gen_menu_art.py
"""
import math
import random
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sprites" / "Menu"
W, H = 640, 360
HORIZON = 214
SUN = (430, 206, 30)            # центр и радиус солнца
# Точки, которые оживляет main_menu.gd (печатаются генератором — менять вместе).
PLATEAU_END = 276               # до этого x плато ровное, дальше склон к обрыву
CLIFF_X = 300                   # обрыв к воде
PORTAL_X = 244                  # центр платформы портала (справа от колонки меню — луч бьёт в чистое небо)
PIER_Y = 314                    # настил пирса
PIER_END = 384                  # конец пирса (x)
LANTERN = (381, 298)            # фонарь на конце пирса
BOAT_POS = (350, 328)           # лодка у пирса (левый верхний угол boat.png)
RUNE = (54, 84, 108)
CLEAR = (0, 0, 0, 0)

SKY = [  # (доля высоты до горизонта, цвет)
    (0.00, (22, 18, 48)),
    (0.22, (38, 26, 76)),
    (0.42, (74, 38, 100)),
    (0.60, (128, 54, 110)),
    (0.75, (190, 84, 104)),
    (0.88, (236, 128, 92)),
    (1.00, (252, 186, 112)),
]
SUN_C = (255, 226, 150)
SUN_RIM = (255, 196, 120)
RIDGE = (112, 58, 116)
RIDGE_LIT = (176, 90, 128)
RIDGE_SNOW = (230, 150, 150)
HILL = (66, 36, 86)
HILL_LIT = (120, 60, 104)
SEA_TOP = (150, 72, 118)
SEA_BOT = (26, 20, 54)
SIL = (20, 14, 34)              # силуэты переднего плана
SIL_2 = (34, 22, 50)
RIM = (214, 112, 110)           # подсветка краёв закатом
RIM_2 = (140, 66, 100)
GRASS = (70, 44, 80)


def _grad(stops, t):
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            k = (t - t0) / max(1e-6, t1 - t0)
            return tuple(int(round(c0[i] + (c1[i] - c0[i]) * k)) for i in range(3))
    return stops[-1][1]


BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def _dither(stops, t, x, y, levels=10):
    """Ступенчатый градиент с упорядоченным дизерингом между ступенями (пиксель-арт)."""
    f = t * levels
    lo = math.floor(f)
    frac = f - lo
    if frac > (BAYER[y % 4][x % 4] + 0.5) / 16:
        lo += 1
    return _grad(stops, min(1.0, lo / levels))


def _noise1(seed, n, octaves=4, base=1.0):
    rnd = random.Random(seed)
    phases = [(rnd.uniform(0, 1000), 2 ** o) for o in range(octaves)]
    return [sum(math.sin(x * 0.012 * f * base + p) / f + math.sin(x * 0.0071 * f * base + p * 1.7) / (f * 2)
                for p, f in phases) for x in range(n)]


def sky() -> Image.Image:
    im = Image.new("RGBA", (W, H), CLEAR)
    px = im.load()
    for y in range(HORIZON + 1):
        for x in range(W):
            px[x, y] = _dither(SKY, y / HORIZON, x, y) + (255,)
    sx, sy, r = SUN
    for y in range(sy - r - 6, sy + r + 1):
        for x in range(sx - r - 6, sx + r + 7):
            d = math.hypot(x - sx, y - sy)
            if y > HORIZON:
                continue
            if d <= r:
                # Ретро-прорези в нижней половине солнца: чем ниже, тем толще.
                dy = y - sy
                if dy > 4:
                    band = 3 + dy // 7
                    if (dy % (band + 3)) < (dy // 9):
                        continue
                px[x, y] = (SUN_C if d < r - 2 else SUN_RIM) + (255,)
            elif d <= r + 6 and (x + y) % 2 == 0 and d <= r + 3:
                c = px[x, y]
                px[x, y] = tuple(min(255, int(c[i] * 0.7 + SUN_RIM[i] * 0.3)) for i in range(3)) + (255,)
    return im


def _ridge(seed, base, amp, sharp):
    n = _noise1(seed, W, 5)
    out = []
    for x in range(W):
        v = n[x]
        v = abs(v) ** sharp * (1 if v >= 0 else -0.4)
        out.append(int(base - v * amp))
    return out


def mountains() -> Image.Image:
    im = Image.new("RGBA", (W, H), CLEAR)
    px = im.load()
    top = _ridge(7, HORIZON - 8, 46, 1.25)
    for x in range(W):
        for y in range(max(0, top[x]), HORIZON + 1):
            slope = top[x] - top[x - 1] if x > 0 else 0
            depth = y - top[x]
            c = RIDGE
            lit = slope > 0 and x < SUN[0] or slope < 0 and x > SUN[0]
            if depth < 3 and lit:
                c = RIDGE_LIT
            if top[x] < HORIZON - 40 and depth < 4 and (x * 7 + y * 3) % 5 != 0:
                c = RIDGE_SNOW if lit else RIDGE_LIT
            # Лёгкая дымка к подножию.
            if depth > 14 and (x + y) % 2 == 0:
                c = tuple(int(c[i] * 0.85 + SKY[-2][1][i] * 0.15) for i in range(3))
            px[x, y] = c + (255,)
    return im


def hills() -> Image.Image:
    im = Image.new("RGBA", (W, H), CLEAR)
    px = im.load()
    top = _ridge(23, HORIZON - 2, 16, 1.0)
    for x in range(W):
        t = top[x]
        for y in range(max(0, t), HORIZON + 1):
            c = HILL_LIT if y - t < 2 and x > 120 else HILL
            px[x, y] = c + (255,)
        # Редкие деревья-зубцы на гребне.
        if (x * 37) % 23 == 0 and x > 60 and t < HORIZON - 7:   # у кромки воды — не надо
            for k in range(5):
                for dx in range(-(4 - k) // 2, (4 - k) // 2 + 1):
                    if 0 <= x + dx < W:
                        px[x + dx, t - k - 1] = HILL + (255,)
    return im


def sea() -> Image.Image:
    im = Image.new("RGBA", (W, H), CLEAR)
    px = im.load()
    stops = [(0.0, SEA_TOP), (0.25, (96, 48, 104)), (0.6, (48, 30, 76)), (1.0, SEA_BOT)]
    for y in range(HORIZON + 1, H):
        t = (y - HORIZON) / (H - HORIZON)
        for x in range(W):
            px[x, y] = _dither(stops, t, x, y, 12) + (255,)
    # Дорожка солнца: короткие горизонтальные штрихи, к зрителю шире и реже.
    rnd = random.Random(3)
    sx = SUN[0]
    for y in range(HORIZON + 1, H, 1):
        t = (y - HORIZON) / (H - HORIZON)
        spread = 10 + t * 70
        count = int(3 + (1 - t) * 4)
        for _ in range(count):
            if rnd.random() > 0.55 + 0.4 * (1 - t):
                continue
            cx = sx + rnd.gauss(0, spread * 0.45)
            ln = int(2 + rnd.random() * (4 + t * 10))
            c = SUN_C if t < 0.12 and rnd.random() < 0.6 else SUN_RIM if t < 0.4 else RIM
            for dx in range(ln):
                xx = int(cx) + dx
                if 0 <= xx < W:
                    px[xx, y] = c + (255,)
    # Линия горизонта — светлая кромка.
    for x in range(W):
        px[x, HORIZON + 1] = _grad([(0, SEA_TOP), (1, SUN_RIM)], max(0, 1 - abs(x - sx) / 200)) + (255,)
    return im


def _pine(px, x, base, h, col, rim=None):
    """Пиксельная сосна: ярусы веток, ствол."""
    tiers = max(3, h // 6)
    for i in range(tiers):
        ty = base - h + i * (h // tiers)
        tw = 2 + i * 2
        for yy in range(h // tiers + 2):
            half = int(tw * (yy + 1) / (h // tiers + 2)) + 1
            for dx in range(-half, half + 1):
                X, Y = x + dx, ty + yy
                if 0 <= X < W and 0 <= Y < H:
                    px[X, Y] = (rim if rim and dx == half and yy < 3 else col) + (255,)
    for yy in range(base - 3, base + 1):
        if 0 <= yy < H:
            px[x, yy] = col + (255,)


# Платформа в палитре силуэтов переднего плана: тёмный камень, грани к закату подсвечены.
STONE = (44, 28, 60)
STONE_L = (128, 62, 96)         # верхняя кромка, освещённая закатом
STONE_D = (30, 20, 44)
STONE_INK = (20, 14, 34)
PLAT_RX, PLAT_RY = 19, 5        # верхний эллипс платформы


def _platform(px, cx, ground):
    """Платформа портала: эллипс-кольцо с бортиком, внутренний диск, 4 блока с рунами."""
    # Платформа лежит на земле (вид сверху-сбоку): задняя кромка эллипса — ровно на линии травы,
    # передняя часть уходит «к зрителю» на тёмный склон, а не висит в воздухе.
    cy = ground + PLAT_RY - 1                     # центр верхней поверхности
    def in_ell(x, y, rx, ry):
        return ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0
    def block(bx, by, w, rise, face=3):
        for y in range(by - rise, by + face):
            for x in range(bx - w // 2, bx + w // 2 + 1):
                c = STONE_L if y == by - rise else (STONE if y < by else STONE_D)
                if x in (bx - w // 2, bx + w // 2):
                    c = STONE_INK if x == bx - w // 2 else (STONE_L if y < by else STONE)
                px[x, y] = c + (255,)
        px[bx, by + 1] = RUNE + (255,)
    # Задний блок — за кольцом.
    block(cx, cy - PLAT_RY, 5, 3, 2)
    # Бортик (боковая стенка) спереди: 3 пикселя вниз от кромки эллипса.
    for x in range(cx - PLAT_RX, cx + PLAT_RX + 1):
        k = 1 - ((x - cx) / PLAT_RX) ** 2
        if k < 0:
            continue
        ey = int(round(cy + PLAT_RY * math.sqrt(k)))
        for y in range(ey, ey + 4):
            c = STONE_D if y < ey + 3 else STONE_INK
            if x > cx + PLAT_RX * 0.55 and y < ey + 3:
                c = STONE                                 # правый бок освещён
            px[x, y] = c + (255,)
    # Верх: кольцо и внутренний диск.
    for y in range(cy - PLAT_RY - 1, cy + PLAT_RY + 2):
        for x in range(cx - PLAT_RX - 1, cx + PLAT_RX + 2):
            if not in_ell(x, y, PLAT_RX, PLAT_RY):
                continue
            edge = not in_ell(x, y - 1, PLAT_RX, PLAT_RY) or not in_ell(x - 1, y, PLAT_RX, PLAT_RY) \
                or not in_ell(x + 1, y, PLAT_RX, PLAT_RY)
            if edge:
                c = STONE_L if y <= cy else STONE
            elif in_ell(x, y, PLAT_RX - 7, PLAT_RY - 1.6):
                inner_edge = not in_ell(x, y - 1, PLAT_RX - 7, PLAT_RY - 1.6)
                c = STONE_INK if inner_edge else STONE_D
            else:
                c = STONE if (x + y) % 5 else STONE_D      # швы плит
                if y < cy - 1:
                    c = STONE_L if (x * 3 + y) % 7 else STONE
            px[x, y] = c + (255,)
    # Боковые и передний блоки (поверх кольца).
    block(cx - PLAT_RX + 1, cy, 5, 4)
    block(cx + PLAT_RX - 1, cy, 5, 4)
    block(cx, cy + PLAT_RY, 7, 3)


def _plateau_y(x: int) -> int:
    n = _noise1(41, W, 4, 2.0)
    return int(262 + n[x] * 5 + max(0, (x - PLATEAU_END)) ** 1.6 * 0.12)


def island() -> Image.Image:
    im = Image.new("RGBA", (W, H), CLEAR)
    px = im.load()
    # Обрыв слева: верх — плато с травой, правый край — скала к воде.
    n = _noise1(41, W, 4, 2.0)
    top = []
    for x in range(W):
        if x < CLIFF_X:
            y = 262 + n[x] * 5 + max(0, (x - PLATEAU_END)) ** 1.6 * 0.12
        else:
            y = H + 10
        top.append(int(y))
    edge = CLIFF_X
    # Под платформой портала — ровная площадка, края плавно переходят в рельеф.
    flat = top[PORTAL_X]
    for x in range(PORTAL_X - 36, PORTAL_X + 37):
        d = abs(x - PORTAL_X)
        k = 1.0 if d <= 26 else 1.0 - (d - 26) / 10.0
        top[x] = int(round(top[x] + (flat - top[x]) * k))
    for x in range(W):
        for y in range(max(0, top[x]), H):
            c = SIL
            if y - top[x] < 2:
                c = GRASS
            elif y - top[x] < 3:
                c = RIM_2
            px[x, y] = c + (255,)
    # Скальный обрыв к воде (вертикальные пласты, подсвеченные справа).
    for y in range(int(top[edge - 1]), H):
        k = (y - top[edge - 1])
        xr = edge - 1 + int(math.sin(y * 0.15) * 3 + k * 0.08)
        for x in range(edge - 40, min(W, xr + 1)):
            px[x, y] = SIL + (255,)
        for x in range(max(0, xr - 1), min(W, xr + 1)):
            px[x, y] = RIM_2 + (255,)
        if y % 9 < 1:
            for x in range(xr - 14, xr - 2):
                if 0 <= x < W:
                    px[x, y] = SIL_2 + (255,)
    # Сосны на плато (дальние — светлее и ниже, ближние — тёмные и высокие).
    for x, h in ((24, 70), (52, 54), (78, 84), (108, 60), (130, 46), (160, 38), (196, 52), (282, 34)):
        _pine(px, x, top[x] + 1, h, SIL, RIM_2)
    # Портал как в игре: круглая каменная платформа на земле с четырьмя рунными блоками
    # (вид сбоку-сверху). Свечение, луч и героя рисует main_menu.gd.
    _platform(px, PORTAL_X, top[PORTAL_X])
    # Пирс: выходит из скалы в море, доски сверху, балка спереди, сваи в воду.
    deck = PIER_Y
    x_start = next(x for x in range(200, W) if px[x, deck][3] == 0) - 3
    for x in range(x_start, PIER_END):
        for y in range(deck, deck + 5):
            if y == deck:
                c = RIM if (x - x_start) % 6 else RIM_2         # стыки досок
            elif y < deck + 3:
                c = (92, 50, 78)
            else:
                c = SIL_2
            px[x, y] = c + (255,)
    for x in range(x_start + 10, PIER_END, 15):
        for y in range(deck + 5, H if x < x_start + 20 else deck + 30):
            px[x, y] = SIL + (255,)
            px[x + 1, y] = (RIM_2 if y < deck + 20 else SIL) + (255,)
        if x >= x_start + 20:
            for y in range(deck + 30, deck + 33):            # свая уходит в воду: рябь
                if (x + y) % 2 == 0:
                    px[x - 1, y] = RIM_2 + (255,)
                    px[x + 2, y] = RIM_2 + (255,)
    # Фонарный столб на конце пирса.
    lx = PIER_END - 3
    for y in range(LANTERN[1] + 4, deck):
        px[lx, y] = SIL + (255,)
        px[lx + 1, y] = SIL_2 + (255,)
    for x in range(lx - 2, lx + 4):                           # перекладина
        px[x, LANTERN[1] + 3] = SIL + (255,)
    for y in range(LANTERN[1] - 3, LANTERN[1] + 3):           # сам фонарь (стекло светится в коде)
        for x in range(LANTERN[0] - 2, LANTERN[0] + 3):
            edge = x in (LANTERN[0] - 2, LANTERN[0] + 2) or y in (LANTERN[1] - 3, LANTERN[1] + 2)
            px[x, y] = (SIL if edge else (255, 210, 120)) + (255,)
    return im


def cloud(seed: int, w: int, h: int) -> Image.Image:
    rnd = random.Random(seed)
    im = Image.new("RGBA", (w, h), CLEAR)
    px = im.load()
    blobs = [(rnd.uniform(w * 0.15, w * 0.85), rnd.uniform(h * 0.35, h * 0.7), rnd.uniform(h * 0.25, h * 0.48))
             for _ in range(7)]
    blobs.append((w * 0.5, h * 0.62, h * 0.38))
    mask = [[False] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            for bx, by, r in blobs:
                if (x - bx) ** 2 + ((y - by) * 1.5) ** 2 <= r * r and y <= h * 0.8:
                    mask[y][x] = True
                    break
    for y in range(h):
        for x in range(w):
            if not mask[y][x]:
                continue
            up = y == 0 or not mask[y - 1][x]
            down = y == h - 1 or not mask[y + 1][x]
            t = y / h
            c = (252, 196, 160) if up else (232, 150, 140) if t < 0.5 else (170, 92, 124)
            if down:
                c = (120, 62, 108)
            px[x, y] = c + (235,)
    return im


def boat() -> Image.Image:
    """Лодка у пирса (силуэт с подсвеченной кромкой), отдельно — в коде покачивается."""
    L, Hh = 50, 12
    im = Image.new("RGBA", (L, Hh), CLEAR)
    p = im.load()
    by = 6
    for i in range(L):
        k = i / (L - 1)
        lift = int(round(max(0.0, k - 0.8) * 20 + max(0.0, 0.1 - k) * 20))
        dep = int(round(6 - abs(k - 0.45) * 6))
        for y in range(by - lift, min(Hh, by + dep)):
            p[i, y] = SIL + (255,)
        p[i, by - lift] = RIM + (255,)
        if by - lift + 1 < Hh:
            p[i, by - lift + 1] = RIM_2 + (255,)
    for i in range(18):                        # весло поперёк лодки
        p[12 + i, by - 3 + i // 6] = SIL_2 + (255,)
    return im


# Маленький герой на платформе портала (в меню телепортируется туда-обратно).
HERO_TINY = [
    "..hhh..",
    ".hhhhh.",
    ".hssshh",
    "..sss..",
    ".rrwrr.",
    "rrrwrrr",
    "rrwrrrr",
    "s.rrr.s",
    "..ddd..",
    "..d.d..",
    "..d.d..",
    ".bb.bb.",
]
HERO_TINY_PAL = {"h": (92, 44, 40), "s": (230, 156, 105), "r": (196, 36, 48), "w": (220, 220, 230),
                 "d": (40, 30, 44), "b": (110, 60, 50)}


def hero_tiny() -> Image.Image:
    """Герой силуэтом, как всё на переднем плане: цвета почти утоплены в тень,
    правый край (к закату) подсвечен."""
    w, h = len(HERO_TINY[0]), len(HERO_TINY)
    im = Image.new("RGBA", (w, h), CLEAR)
    on = lambda x, y: 0 <= x < w and 0 <= y < h and HERO_TINY[y][x] in HERO_TINY_PAL
    for y, row in enumerate(HERO_TINY):
        for x, ch in enumerate(row):
            if ch not in HERO_TINY_PAL:
                continue
            c = HERO_TINY_PAL[ch]
            c = tuple(int(SIL[i] * 0.72 + c[i] * 0.28) for i in range(3))
            if not on(x + 1, y):
                c = RIM if y < h - 3 else RIM_2
            elif not on(x, y - 1) and y < 3:
                c = RIM_2
            im.putpixel((x, y), c + (255,))
    return im


def hero_tiny_mask() -> Image.Image:
    """Белый силуэт героя — для свечения при телепорте."""
    im = hero_tiny()
    out = Image.new("RGBA", im.size, CLEAR)
    for y in range(im.height):
        for x in range(im.width):
            if im.getpixel((x, y))[3]:
                out.putpixel((x, y), (255, 255, 255, 255))
    return out


FONT = ROOT / "Assets" / "UI" / "Fonts" / "FusionPixel" / "fusion-pixel-10px-proportional-latin.ttf"
GOLD_ROWS = [(255, 244, 196), (255, 230, 140), (255, 213, 105), (255, 213, 105), (255, 200, 92),
             (250, 184, 80), (240, 164, 66), (226, 144, 52), (209, 124, 40), (184, 100, 34)]
T_INK = (37, 19, 26, 255)
T_SHADOW = (96, 36, 52, 255)
# Солнечный камень вместо «O»: раскалённое ядро, каменная оправа, лучи.
SUN_CORE = [(255, 250, 220), (255, 232, 150), (255, 200, 90), (244, 150, 50), (214, 98, 34)]
SUN_STONE = (122, 112, 120)
SUN_STONE_LIT = (168, 158, 164)


def _glyph_mask(text: str) -> list:
    """Строка шрифтом игры в 2x (20px: штрих 2px, заглавные 14px) -> маска пикселей [y][x]."""
    from PIL import ImageDraw, ImageFont
    f = ImageFont.truetype(str(FONT), 20)
    im = Image.new("L", (20 * len(text) + 8, 40), 0)
    d = ImageDraw.Draw(im)
    d.fontmode = "1"
    d.text((0, 0), text, font=f, fill=255)
    bb = im.getbbox()
    im = im.crop((bb[0], bb[1], bb[2], bb[3]))
    return [[im.getpixel((x, y)) > 127 for x in range(im.width)] for y in range(im.height)]


def title() -> Image.Image:
    """Логотип SUNSTONE: золото с градиентом, контур, объёмная тень; «O» — солнечный камень."""
    left = _glyph_mask("SUNST")
    right = _glyph_mask("NE")
    cap = len(left)                              # высота заглавных (14)
    gem = cap + 2                                # камень чуть крупнее букв
    gap = 3
    pad = 4                                      # место под лучи
    w = pad + len(left[0]) + gap + gem + gap + len(right[0]) + pad
    h = cap + pad * 2 + 3
    fill = {}                                    # (x, y) -> цвет (буквы и оправа — с тенью)
    glow = {}                                    # лучи — без тени и контура
    def put(mask, ox, oy):
        for y, row in enumerate(mask):
            for x, on in enumerate(row):
                if on:
                    fill[(ox + x, oy + y)] = GOLD_ROWS[min(len(GOLD_ROWS) - 1, y * len(GOLD_ROWS) // len(mask))] + (255,)
    put(left, pad, pad)
    gx = pad + len(left[0]) + gap
    put(right, gx + gem + gap, pad)
    # Камень: круг диаметром gem, каменная оправа 2px, внутри — раскалённое ядро.
    cx, cy = gx + (gem - 1) / 2.0, pad - 1 + (gem - 1) / 2.0
    r = gem / 2.0
    for y in range(int(cy - r) - 1, int(cy + r) + 2):
        for x in range(int(cx - r) - 1, int(cx + r) + 2):
            d = math.hypot(x - cx, y - cy)
            if d <= r:
                if d > r - 2.2:
                    lit = (x - cx) + (y - cy) < 0
                    fill[(x, y)] = (SUN_STONE_LIT if lit else SUN_STONE) + (255,)
                else:
                    k = min(len(SUN_CORE) - 1, int(d / (r - 2.2) * len(SUN_CORE)))
                    fill[(x, y)] = SUN_CORE[k] + (255,)
    fill[(int(cx) - 2, int(cy) - 2)] = (255, 255, 255, 255)   # блик
    # Лучи: 8 коротких, от оправы наружу.
    for i in range(8):
        a = i * math.pi / 4
        for t in (r + 1.4, r + 2.6):
            p = (int(round(cx + math.cos(a) * t)), int(round(cy + math.sin(a) * t)))
            if p not in fill:
                glow[p] = (255, 214, 110, 255) if t < r + 2 else (255, 170, 70, 200)
    im = Image.new("RGBA", (w, h), CLEAR)
    shadow = {(x + dx, y + dy) for (x, y) in fill for dx, dy in ((1, 1), (1, 2), (0, 2))} - set(fill)
    body = set(fill) | shadow
    outline = {(x + dx, y + dy) for (x, y) in body for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))} - body
    for p in outline:
        if 0 <= p[0] < w and 0 <= p[1] < h and p not in glow:
            im.putpixel(p, T_INK)
    for p in shadow:
        if 0 <= p[0] < w and 0 <= p[1] < h:
            im.putpixel(p, T_SHADOW)
    for p, c in glow.items():
        if 0 <= p[0] < w and 0 <= p[1] < h and p not in body:
            im.putpixel(p, c)
    for p, c in fill.items():
        im.putpixel(p, c)
    return im.crop(im.getbbox())


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    sky().save(OUT / "sky.png")
    mountains().save(OUT / "mountains.png")
    hills().save(OUT / "hills.png")
    sea().save(OUT / "sea.png")
    island().save(OUT / "island.png")
    for i, (w, h) in enumerate(((96, 26), (70, 20), (120, 30), (54, 16))):
        cloud(100 + i, w, h).save(OUT / f"cloud_{i}.png")
    title().save(OUT / "title.png")
    boat().save(OUT / "boat.png")
    hero_tiny().save(OUT / "hero_tiny.png")
    hero_tiny_mask().save(OUT / "hero_tiny_glow.png")
    print("portal centre", (PORTAL_X, _plateau_y(PORTAL_X) + PLAT_RY - 1), "| LANTERN", LANTERN, "| BOAT_POS", BOAT_POS)
    print("saved to", OUT)


if __name__ == "__main__":
    main()
