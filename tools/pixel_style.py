"""Единый пиксель-арт стиль для персонажей (герой + торговец).

Запуск из корня проекта:  python tools/pixel_style.py
Исходники не меняются; результат пишется в:
  Sprites/Adventurer/STYLED/<ANIM>/<name>.png
  Sprites/Merchant and shop/Characters/NPC Merchant-<anim>-styled.png

Проход стиля (одинаковый для обоих):
  1. (только торговец) уменьшение 0.8 с возвратом в исходную палитру —
     размер пикселя на экране = как у героя при scale 3;
  2. внешний контур 1px цвета OUTLINE там, где край силуэта светлый
     (уже тёмные края героя не утолщаются);
  3. верхний блик: верхний край светлых областей поднимается на тон
     (свет сверху) — объём и читаемость деталей;
  4. FX ударов (большие белые/серые дуги) не обводятся, а получают
     двухтоновый край; мелкие искры/частицы тоже не обводятся;
  5. (только торговец) глаза — два тёмных пикселя на лице.
"""
import os
from PIL import Image

OUTLINE = (40, 22, 30, 255)
DARK_LUM = 62          # край темнее этого уже считается контуром
PARTICLE_MAX = 12      # компоненты меньше — частицы, без контура
FX_COLORS = {(255, 255, 255): (199, 207, 221), (199, 207, 221): (150, 163, 190)}
FX_MIN = 40            # одноцветная компонента FX-цвета больше этого — дуга удара
N4 = ((1, 0), (-1, 0), (0, 1), (0, -1))
N8 = N4 + ((1, 1), (1, -1), (-1, 1), (-1, -1))


def lum(c):
    return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]


def components(img, pred, nbrs=N8):
    w, h = img.size
    p = img.load()
    seen, comps = set(), []
    for y in range(h):
        for x in range(w):
            if (x, y) in seen or not pred(p[x, y]):
                continue
            stack, comp = [(x, y)], []
            seen.add((x, y))
            while stack:
                cx, cy = stack.pop()
                comp.append((cx, cy))
                for dx, dy in nbrs:
                    X, Y = cx + dx, cy + dy
                    if 0 <= X < w and 0 <= Y < h and (X, Y) not in seen and pred(p[X, Y]):
                        if pred is not None and (pred(p[X, Y])):
                            seen.add((X, Y))
                            stack.append((X, Y))
            comps.append(comp)
    return comps


def make_lighter(palette):
    """Для цвета — ближайший по оттенку более светлый цвет палитры (на 1 тон)."""
    cache = {}

    def lighter(c):
        if c in cache:
            return cache[c]
        L = lum(c)
        best, bd = None, 1e9
        for q in palette:
            dl = lum(q) - L
            if not (8 <= dl <= 70):
                continue
            # близость оттенка: сравниваем нормированные цвета
            s1, s2 = sum(c[:3]) or 1, sum(q[:3]) or 1
            hd = sum((c[i] / s1 - q[i] / s2) ** 2 for i in range(3)) * 4000
            d = hd + dl * 0.6
            if d < bd:
                best, bd = q, d
        cache[c] = best if best is not None and bd < 60 else None
        return cache[c]
    return lighter


def style_frame(fr, lighter, use_fx):
    w, h = fr.size
    fr = fr.copy()
    p = fr.load()

    fx = set()
    if use_fx:
        for col in FX_COLORS:
            for comp in components(fr, lambda c, col=col: c[3] == 255 and c[:3] == col, N4):
                if len(comp) >= FX_MIN:
                    fx.update(comp)
    particles = set()
    for comp in components(fr, lambda c: c[3] == 255):
        if len(comp) < PARTICLE_MAX:
            particles.update(comp)

    def body(x, y):
        return 0 <= x < w and 0 <= y < h and p[x, y][3] == 255 and (x, y) not in fx and (x, y) not in particles

    # 3. верхний блик (до контура, по исходному силуэту)
    rim = []
    for y in range(h):
        for x in range(w):
            if body(x, y) and lum(p[x, y]) >= 70 and (y == 0 or p[x, y - 1][3] == 0):
                if body(x, y + 1):            # не трогаем однопиксельные кончики
                    l = lighter(p[x, y][:3] + (255,))
                    if l:
                        rim.append((x, y, l))
    for x, y, l in rim:
        p[x, y] = l

    # 4. двухтоновый край FX
    edge = []
    for (x, y) in fx:
        if any(not (0 <= x + dx < w and 0 <= y + dy < h) or p[x + dx, y + dy][3] == 0 for dx, dy in N4):
            edge.append((x, y, FX_COLORS[p[x, y][:3]] + (255,)))
    for x, y, c in edge:
        p[x, y] = c

    # 2. контур
    out = fr.copy()
    q = out.load()
    for y in range(h):
        for x in range(w):
            if p[x, y][3] != 0:
                continue
            for dx, dy in N4:
                X, Y = x + dx, y + dy
                if body(X, Y) and lum(p[X, Y]) >= DARK_LUM:
                    q[x, y] = OUTLINE
                    break
    return out


def split(sheet, fw, fh):
    return [sheet.crop((i * fw, 0, i * fw + fw, fh)) for i in range(sheet.width // fw)]


def join(frames):
    fw, fh = frames[0].size
    res = Image.new('RGBA', (fw * len(frames), fh), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        res.paste(f, (i * fw, 0))
    return res


def palette_of(img):
    return [c for _, c in img.getcolors(1 << 16) if c[3] == 255]


# ---------------------------------------------------------------- торговец
MERCHANT_DIR = 'Sprites/Merchant and shop/Characters/'
MERCHANT_SHEETS = ['idle', 'interacting-entry', 'interacting-loop', 'interacting-rest']
M_FW, M_SCALE = 110, 0.8
SKIN = {(255, 189, 133), (251, 183, 117), (254, 142, 99), (252, 163, 114), (255, 191, 147),
        (255, 229, 194), (255, 211, 158), (255, 203, 158)}
# Глаза как у героя: тёмное веко/бровь сверху, под ним белок + цветная радужка.
EYE_LID = (28, 18, 28, 255)       # тот же тёмный, что у век героя
EYE_WHITE = (255, 255, 255, 255)
EYE_IRIS = (24, 88, 86, 255)      # тёмно-бирюзовый из палитры торговца


def downscale(fr, pal, ow):
    r, g, b, a = fr.split()
    zero = Image.new('L', fr.size, 0)
    pm = Image.merge('RGBA', [Image.composite(ch, zero, a) for ch in (r, g, b)] + [a])
    small = pm.resize((ow, ow), Image.BOX)
    out = Image.new('RGBA', (ow, ow), (0, 0, 0, 0))
    px, po = small.load(), out.load()
    cache = {}
    for y in range(ow):
        for x in range(ow):
            R, G, B, A = px[x, y]
            if A >= 110:
                c = (R * 255 // A, G * 255 // A, B * 255 // A)
                if c not in cache:
                    cache[c] = min(pal, key=lambda q: (q[0] - c[0]) ** 2 * 3 + (q[1] - c[1]) ** 2 * 4 + (q[2] - c[2]) ** 2 * 2)
                po[x, y] = cache[c]
    return out


def paint_eyes(fr):
    """Глаза как у героя: каждый 2x2 = 4 пикселя — сверху бровь/веко (2px тёмные),
    снизу белок + радужка. Лист смотрит вправо, поэтому радужка с правой стороны
    (взгляд вперёд). Дальний глаз — [xr-4, xr-3], ближний — [xr-1, xr], между ними 1px кожи."""
    p = fr.load()
    skin = lambda x, y: p[x, y][3] == 255 and p[x, y][:3] in SKIN
    rows = {y: [x for x in range(47, 56) if skin(x, y)] for y in range(30, 45)}
    top = next((y for y in range(30, 45) if len(rows[y]) >= 2), None)
    if top is None:
        return
    ey = top + 2
    if not rows[ey]:
        return
    xr = max(rows[ey])
    for x0 in (xr - 4, xr - 1):
        for x, col in ((x0, EYE_WHITE), (x0 + 1, EYE_IRIS)):
            if skin(x, ey):
                p[x, ey] = col
            p[x, ey - 1] = EYE_LID


def build_merchant():
    ow = round(M_FW * M_SCALE)
    for name in MERCHANT_SHEETS:
        src = Image.open(f'{MERCHANT_DIR}NPC Merchant-{name}.png').convert('RGBA')
        pal = palette_of(src)
        lighter = make_lighter(pal)
        frames = []
        for fr in split(src, M_FW, M_FW):
            s = downscale(fr, pal, ow)
            paint_eyes(s)
            frames.append(style_frame(s, lighter, use_fx=False))
        dst = f'{MERCHANT_DIR}NPC Merchant-{name}-styled.png'
        join(frames).save(dst)
        print(dst, len(frames), 'frames', ow, 'px')


# ---------------------------------------------------------------- миньон голема
MINION_DIR = 'Sprites/Golem_minion/Sprites/'
MINION_OUT = 'Sprites/Golem_minion/STYLED/'
MN_FW, MN_FH = 158, 125
MN_SCALE = 2 / 3          # в сцене scale 3 -> плотность пикселя как у героя


def downscale_rect(fr, pal, ow, oh):
    r, g, b, a = fr.split()
    zero = Image.new('L', fr.size, 0)
    pm = Image.merge('RGBA', [Image.composite(ch, zero, a) for ch in (r, g, b)] + [a])
    small = pm.resize((ow, oh), Image.BOX)
    out = Image.new('RGBA', (ow, oh), (0, 0, 0, 0))
    px, po = small.load(), out.load()
    cache = {}
    for y in range(oh):
        for x in range(ow):
            R, G, B, A = px[x, y]
            if A >= 110:
                c = (R * 255 // A, G * 255 // A, B * 255 // A)
                if c not in cache:
                    cache[c] = min(pal, key=lambda q: (q[0] - c[0]) ** 2 * 3 + (q[1] - c[1]) ** 2 * 4 + (q[2] - c[2]) ** 2 * 2)
                po[x, y] = cache[c]
    return out


def build_minion():
    ow, oh = round(MN_FW * MN_SCALE), round(MN_FH * MN_SCALE)
    os.makedirs(MINION_OUT, exist_ok=True)
    for name in ('IDLE', 'WALK', 'ATTACK', 'HURT', 'DEATH'):
        src = Image.open(f'{MINION_DIR}{name}.png').convert('RGBA')
        pal = palette_of(src)
        lighter = make_lighter(pal)
        frames = [style_frame(downscale_rect(f, pal, ow, oh), lighter, use_fx=(name == 'ATTACK'))
                  for f in split(src, MN_FW, MN_FH)]
        join(frames).save(f'{MINION_OUT}{name}.png')
        print(f'{MINION_OUT}{name}.png', len(frames), 'frames', ow, 'x', oh)


# ---------------------------------------------------------------- герой
HERO_DIR = 'Sprites/Adventurer/'
HERO_OUT = 'Sprites/Adventurer/STYLED/'
H_FW, H_FH = 96, 80


def build_hero():
    # Все папки анимаций героя (кроме STYLED). HURT начинается с белой вспышки-силуэта —
    # её обводим как тело, поэтому FX-режим (без контура у белых пятен) только для ударов/рывка/лечения.
    anims = sorted(d for d in os.listdir(HERO_DIR) if os.path.isdir(HERO_DIR + d) and d != 'STYLED')
    for anim in anims:
        for fn in sorted(os.listdir(HERO_DIR + anim)):
            if not fn.endswith('.png'):
                continue
            src = Image.open(f'{HERO_DIR}{anim}/{fn}').convert('RGBA')
            lighter = make_lighter(palette_of(src))
            frames = [style_frame(f, lighter, use_fx=anim.startswith('ATTACK') or anim in ('DASH', 'HEAL')) for f in split(src, H_FW, H_FH)]
            os.makedirs(HERO_OUT + anim, exist_ok=True)
            dst = f'{HERO_OUT}{anim}/{fn}'
            join(frames).save(dst)
            print(dst)


if __name__ == '__main__':
    import sys
    if 'minion' in sys.argv:
        build_minion()
        sys.exit()
    build_merchant()
    if 'merchant' not in sys.argv:
        build_minion()
        build_hero()
