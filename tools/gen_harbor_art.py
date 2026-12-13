"""Генератор пиксель-арта пристани и лодки для вступительной катсцены.

Рисует в «родном» разрешении (в игре спрайты увеличены ровно x2, как мост и пропсы):
  Sprites/Harbor/pier.png        — деревянная пристань 32x136, смотрит вниз (на юг, в воду)
  Sprites/Harbor/boat.png        — лодка 40x80, нос вверх (вид 3/4 сверху)
  Sprites/Harbor/boat_front.png  — кормовая часть лодки (рисуется поверх героя: «ноги в лодке»)
  Sprites/Harbor/rower_body.png  — герой со спины (idle_up) без рук, 12 кадров гребка (наклон)
  Sprites/Harbor/rower_arms.png  — вёсла и руки на них, 12 кадров гребка (поверх лодки)

Запуск: python tools/gen_harbor_art.py
"""
import math
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sprites" / "Harbor"

# Палитра взята из тайлсета Grass Land (мост, пеньки, камни): приглушённое дерево без
# чёрного контура, иначе пристань и лодка «вырываются» из мягкой картинки острова.
INK = (95, 67, 60, 255)        # #5f433c — самый тёмный, как контуры пропсов
DARK = (125, 91, 80, 255)      # #7d5b50
WOOD_D = (142, 112, 79, 255)   # #8e704f
WOOD = (164, 124, 91, 255)     # #a47c5b
WOOD_L = (177, 134, 100, 255)  # #b18664
WOOD_H = (201, 166, 129, 255)  # #c9a681
NAIL = (125, 91, 80, 255)
WET = (88, 112, 102, 255)      # свая под водой — смешана с цветом воды
WET_L = (107, 135, 120, 255)
CLEAR = (0, 0, 0, 0)

# Нижняя граница «передней» части лодки (строки >= FRONT_ROW рисуются поверх героя).
FRONT_ROW = 50


def pier() -> Image.Image:
    w, h = 32, 136
    im = Image.new("RGBA", (w, h), CLEAR)
    px = im.load()
    deck_end = h - 12   # дальше — торец и сваи
    # Настил из поперечных досок.
    for y in range(deck_end):
        plank = y // 6
        row_in = y % 6
        for x in range(3, w - 3):
            # Низкий контраст: щель между досками чуть темнее, доски почти одного тона,
            # редкие волокна — как деревянные пропсы тайлсета.
            if row_in == 5:
                c = WOOD_D
            else:
                c = WOOD_L if plank % 3 else WOOD
                if row_in == 0:
                    c = WOOD_H
                if (x * 7 + plank * 13) % 17 == 0 and row_in == 2:
                    c = WOOD
            px[x, y] = c
    # Продольные балки по краям.
    for y in range(deck_end):
        px[0, y] = INK
        px[w - 1, y] = INK
        for x in (1, 2):
            px[x, y] = WOOD_D if x == 1 else WOOD
        for x in (w - 3, w - 2):
            px[x, y] = WOOD if x == w - 3 else WOOD_D
    # Столбики-тумбы каждые 32 строки.
    for y0 in range(10, deck_end - 6, 32):
        for side in (0, w - 5):
            for y in range(y0, y0 + 6):
                for x in range(side, side + 5):
                    edge = x in (side, side + 4) or y in (y0, y0 + 5)
                    px[x, y] = DARK if edge else (WOOD_H if y == y0 + 1 else WOOD)
    # Торец настила.
    for y in range(deck_end, deck_end + 4):
        for x in range(w):
            px[x, y] = INK if x in (0, w - 1) or y == deck_end + 3 else (WOOD_D if y > deck_end else DARK)
    # Сваи, уходящие в воду.
    for cx in (3, w - 7, 13):
        for y in range(deck_end + 4, h):
            for x in range(cx, cx + 4):
                wet = y > deck_end + 7
                c = (WET if x in (cx, cx + 3) else WET_L) if wet else (WOOD_D if x in (cx, cx + 3) else WOOD)
                px[x, y] = c
    return im


def _half_width(y: int) -> float:
    """Полуширина корпуса по строке (нос сверху, корма снизу)."""
    if y < 20:          # сужение к носу
        return 3 + (y / 20.0) ** 0.6 * 16
    if y < 58:
        return 19
    return 19 - ((y - 58) / 12.0) ** 2 * 5   # скруглённая корма


def boat() -> Image.Image:
    w, h = 40, 80
    im = Image.new("RGBA", (w, h), CLEAR)
    px = im.load()
    cx = w / 2 - 0.5
    hull_end = 70          # строки 0..69 — палуба/борта сверху, ниже — внешняя стенка кормы
    inside = {}
    for y in range(hull_end):
        hw = _half_width(y)
        for x in range(w):
            d = abs(x - cx)
            if d > hw:
                continue
            inner = hw - d
            if inner < 1:
                c = INK
            elif inner < 2:
                c = WOOD_H                # кромка борта
            elif inner < 4:
                c = WOOD_L                # толщина борта
            elif y < 6 or y > hull_end - 4:
                c = WOOD_L
            else:
                c = WOOD_D if (y % 5 == 0) else DARK   # дно с досками
                inside[(x, y)] = True
            px[x, y] = c
    # Внешняя стенка кормы (видна в 3/4): полоса под корпусом.
    for y in range(hull_end, h):
        hw = _half_width(hull_end - 1) - (y - hull_end) * 0.6
        for x in range(w):
            d = abs(x - cx)
            if d > hw:
                continue
            edge = d > hw - 1 or y == h - 1
            stripe = (y - hull_end) == 4
            px[x, y] = INK if edge else (WOOD if stripe else WOOD_D)
    # Скамьи: носовая и кормовая.
    for y0 in (22, FRONT_ROW + 2):
        for y in range(y0, y0 + 5):
            hw = _half_width(y)
            for x in range(w):
                d = abs(x - cx)
                if d <= hw - 2:
                    c = WOOD_H if y == y0 else (INK if y == y0 + 4 else WOOD_L)
                    px[x, y] = c
    # Уключины.
    for y in (45, 46):
        px[1, y] = INK
        px[w - 2, y] = INK
    # Нос: кольцо для каната.
    px[int(cx), 1] = WOOD_H
    px[int(cx) + 1, 1] = WOOD_H
    return im


def boat_front(full: Image.Image) -> Image.Image:
    front = Image.new("RGBA", full.size, CLEAR)
    w, h = full.size
    for y in range(FRONT_ROW, h):
        for x in range(w):
            front.putpixel((x, y), full.getpixel((x, y)))
    # Борта выше кормы тоже перекрывают героя по бокам.
    for y in range(40, FRONT_ROW):
        hw = _half_width(y)
        cx = w / 2 - 0.5
        for x in range(w):
            if hw - 4 <= abs(x - cx) <= hw:
                front.putpixel((x, y), full.getpixel((x, y)))
    return front


HERO_IDLE_UP = ROOT / "Sprites" / "Adventurer" / "STYLED" / "IDLE" / "idle_up.png"
# Палитра героя (Adventurer).
H_INK = (40, 22, 30, 255)       # #28161e — контур
H_SLEEVE = (255, 255, 255, 255)
H_SLEEVE_M = (199, 207, 221, 255)
H_SLEEVE_D = (180, 180, 180, 255)
H_SKIN = (230, 156, 105, 255)
H_SKIN_D = (191, 111, 74, 255)

# --- Гребец ------------------------------------------------------------------------------
# Герой сидит лицом к носу (вверх) и гребёт «на себя»: на проводке руки тянут вёсла от носа
# к поясу, лопасти в воде идут назад, к корме, — лодку толкает вперёд. На возврате лопасти
# подняты над водой и выносятся вперёд.
# Кадры 96x80 (кадр героя), в игре x3. Кадр 0 — захват (руки вытянуты вперёд, лопасти у носа),
# ROW_FRAMES/2 — конец проводки (руки у пояса, лопасти у кормы).
ROW_FRAMES = 12
HERO_CX = 48          # ось симметрии кадра героя
HERO_CY = 40
SEAT_Y = 2.0          # Harbor.PLAYER_IN_BOAT.y
# Весло (координаты лодки в игре, px): поворачивается вокруг точки у плеча гребца —
# кулак на рукояти и лопасть ходят в одну сторону.
OAR_ROOT = (17.0, 8.0)
OAR_HAND = 18.0       # от точки поворота до кулака
OAR_TIP = 72.0        # до конца лопасти
OAR_CATCH = math.radians(-48)    # захват: лопасть впереди (вверху)
OAR_FINISH = math.radians(34)    # конец проводки: лопасть позади
# Весло — дерево из палитры лодки (без чёрного контура, как лодка).
OAR_LIGHT = (201, 166, 129, 255)
OAR_MID = (164, 124, 91, 255)
OAR_DARK = (125, 91, 80, 255)
OAR_INK = (95, 67, 60, 255)


def _to_px(p):
    """Координаты лодки (игровые px) -> пиксель кадра героя."""
    return (p[0] / 3 + HERO_CX, (p[1] - SEAT_Y) / 3 + HERO_CY)


def _row_state(i: int) -> dict:
    """Положение весла и наклон корпуса для кадра i (правая сторона; левая — зеркально)."""
    k = i / ROW_FRAMES
    # Плавно: захват -> конец проводки (первая половина цикла) -> обратно.
    w = 0.5 - 0.5 * math.cos(2 * math.pi * k)
    ang = OAR_CATCH + (OAR_FINISH - OAR_CATCH) * w
    lift = max(0.0, -math.sin(2 * math.pi * k))      # возврат: лопасть над водой
    d = (math.cos(ang), math.sin(ang))
    hand = (OAR_ROOT[0] + d[0] * OAR_HAND, OAR_ROOT[1] + d[1] * OAR_HAND)
    tip = (OAR_ROOT[0] + d[0] * OAR_TIP, OAR_ROOT[1] + d[1] * OAR_TIP - lift * 7.0)
    # На захвате тянется вперёд (вверх), в конце проводки откинулся назад.
    lean = round(-math.cos(2 * math.pi * k))
    return {"hand": hand, "tip": tip, "lift": lift, "lean": lean, "w": w}


def _armless_hero() -> Image.Image:
    frame = Image.open(HERO_IDLE_UP).convert("RGBA").crop((0, 0, 96, 80))
    for y in range(41, 49):
        for x in list(range(38, 42)) + list(range(54, 58)):
            frame.putpixel((x, y), CLEAR)
    for y in range(41, 48):
        for x in (42, 53):
            if frame.getpixel((x, y))[3]:
                frame.putpixel((x, y), H_INK)
    return frame


def _line_pts(a, b):
    """Пиксели отрезка (Брезенхэм)."""
    (x0, y0), (x1, y1) = a, b
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx, sy = (1 if x1 > x0 else -1), (1 if y1 > y0 else -1)
    err = dx + dy
    pts = []
    while True:
        pts.append((x0, y0))
        if (x0, y0) == (x1, y1):
            return pts
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x0 += sx
        if e2 <= dx:
            err += dx
            y0 += sy


def _ipt(p):
    return (int(math.floor(p[0])), int(math.floor(p[1])))


def _oar_px(st: dict) -> dict:
    """Пиксели правого весла: древко 2px (светлое сверху, тень снизу), лопасть-лопатка."""
    px = {}
    hand, tip = _to_px(st["hand"]), _to_px(st["tip"])
    # Рукоять чуть торчит из кулака внутрь лодки.
    dx, dy = tip[0] - hand[0], tip[1] - hand[1]
    ln = math.hypot(dx, dy)
    ux, uy = dx / ln, dy / ln
    start = (hand[0] - ux * 1.0, hand[1] - uy * 1.0)
    blade_from = 0.62                         # доля длины, где начинается лопасть
    pts = _line_pts(_ipt(start), _ipt(tip))
    n = len(pts)
    for j, (x, y) in enumerate(pts):
        t = j / max(1, n - 1)
        if t < blade_from:
            px[(x, y)] = OAR_LIGHT
            px.setdefault((x, y + 1), OAR_DARK)
        else:
            # Лопасть шире к концу: 3-4px поперёк.
            px[(x, y - 1)] = OAR_LIGHT
            px[(x, y)] = OAR_MID
            px[(x, y + 1)] = OAR_MID
            px[(x, y + 2)] = OAR_DARK
            if t > 0.75:
                px.setdefault((x, y - 2), OAR_LIGHT)
                px.setdefault((x, y + 3), OAR_DARK)
    out = {}
    for (x, y) in px:
        for ddx, ddy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            q = (x + ddx, y + ddy)
            if q not in px:
                out[q] = OAR_INK
    out.update(px)
    return out


def _arm_px(st: dict) -> dict:
    """Пиксели правой руки: плечо -> локоть -> кулак на рукояти. Рукав 2px, кисть 2x2, контур."""
    lean = st["lean"]
    shoulder = (HERO_CX + 6, HERO_CY + lean)
    hx, hy = _to_px(st["hand"])
    grip = (int(round(hx - 1)), int(round(hy - 1)))   # левый верхний пиксель кулака 2x2
    hand_c = (grip[0], grip[1])
    # Чем ниже кулак относительно плеча, тем сильнее локти согнуты и разведены.
    bend = 0.35 + 0.65 * max(0.0, min(1.0, (hand_c[1] - shoulder[1]) / 6.0))
    elbow = (int(round((shoulder[0] + hand_c[0]) / 2 + 1 + 2 * bend)),
             int(round((shoulder[1] + hand_c[1]) / 2 + bend)))
    px = {}
    for a, b in ((shoulder, elbow), (elbow, hand_c)):
        for x, y in _line_pts(a, b):
            px[(x, y)] = H_SLEEVE_D          # внешняя сторона — в тени
            px[(x - 1, y)] = H_SLEEVE        # внутренняя (к телу) — на свету
    px[elbow] = H_SLEEVE_M
    for ddx in (0, 1):
        for ddy in (0, 1):
            px[(grip[0] + ddx, grip[1] + ddy)] = H_SKIN
    px[(grip[0] + 1, grip[1] + 1)] = H_SKIN_D
    out = {}
    for (x, y) in px:
        for ddx, ddy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            q = (x + ddx, y + ddy)
            if q not in px:
                out[q] = H_INK
    out.update(px)
    return out


def _mirror(px: dict) -> dict:
    """Правая сторона -> левая (свет и тень меняются местами, свет всегда к телу)."""
    swap = {H_SLEEVE: H_SLEEVE, H_SLEEVE_D: H_SLEEVE_D}
    return {(2 * HERO_CX - x, y): swap.get(c, c) for (x, y), c in px.items()}


def rower_sheets() -> tuple:
    """Лист тела (без рук, с наклоном) и лист «вёсла + руки»: ROW_FRAMES кадров 96x80 в строку."""
    hero = _armless_hero()
    body = Image.new("RGBA", (96 * ROW_FRAMES, 80), CLEAR)
    arms = Image.new("RGBA", (96 * ROW_FRAMES, 80), CLEAR)
    for i in range(ROW_FRAMES):
        st = _row_state(i)
        body.alpha_composite(hero, (96 * i, st["lean"]))
        layer = {}
        for part in (_oar_px(st), _arm_px(st)):     # кулак поверх рукояти
            layer.update(part)
            layer.update(_mirror(part))
        for (x, y), col in layer.items():
            if 0 <= x < 96 and 0 <= y < 80:
                arms.putpixel((96 * i + x, y), col)
    return body, arms


def row_blades() -> list:
    """Конец правой лопасти по кадрам, в координатах лодки (для всплесков в harbor.gd)."""
    return [_row_state(i)["tip"] for i in range(ROW_FRAMES)]


def print_row_blades() -> None:
    print("ROW_BLADES := [" + ", ".join("Vector2(%.0f, %.0f)" % p for p in row_blades()) + "]")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    pier().save(OUT / "pier.png")
    b = boat()
    b.save(OUT / "boat.png")
    boat_front(b).save(OUT / "boat_front.png")
    body, arms = rower_sheets()
    body.save(OUT / "rower_body.png")
    arms.save(OUT / "rower_arms.png")
    print_row_blades()
    print("saved to", OUT)


if __name__ == "__main__":
    main()
