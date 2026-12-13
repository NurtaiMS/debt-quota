"""Пиксель-арт плашки героя в HUD (сетка HUD 640x360, в игре x2).

  Sprites/UI/hud_hp_frame.png — рамка полосы HP: тёмный контур, «рельсы» сверху и снизу,
                                заострённый правый конец с шевронами. Середина прозрачная —
                                заливку (HP, след урона) рисует hud_widgets.gd под рамкой.
  Sprites/UI/hud_portrait.png — восьмиугольный медальон с головой героя (idle_down, кадр 0),
                                волосы выходят за верхний край; закрывает левый край полосы.

Геометрия полосы (FILL_*, концы строк заливки — fill_row_ends()) продублирована в hud_widgets.gd
(HpBar.FILL, HpBar.ROW_ENDS) — менять вместе.

Запуск: python tools/gen_hud_art.py
"""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Sprites" / "UI"
HERO_IDLE_DOWN = ROOT / "Sprites" / "Adventurer" / "STYLED" / "IDLE" / "idle_down.png"

CLEAR = (0, 0, 0, 0)
INK = (37, 19, 26, 255)        # UIKit.C_INK
WELL = (24, 12, 18, 255)       # дно полосы (пустое HP)
RAIL = (92, 74, 90, 255)       # «рельсы» вдоль полосы
RAIL_D = (64, 48, 62, 255)

# Полоса HP.
BAR_W = 132
BAR_H = 16
TIP = 7                        # длина заострения справа
FILL_X0 = 3                    # заливка: от x = FILL_X0 до острия, строки [FILL_Y0, FILL_Y0 + FILL_H)
FILL_Y0 = 4
FILL_H = 8


def _inside(x: int, y: int) -> bool:
    """Силуэт полосы: прямоугольник с ромбовидным заострением справа (и чуть слева)."""
    cy = (BAR_H - 1) / 2.0
    dy = abs(y - cy)
    if x > BAR_W - 1 - TIP:
        return dy <= (BAR_W - 1 - x) * (cy / TIP) + 0.01
    if x < 2:
        return dy <= cy - (2 - x) * 2
    return True


def hp_frame() -> Image.Image:
    im = Image.new("RGBA", (BAR_W, BAR_H), CLEAR)
    px = im.load()
    for y in range(BAR_H):
        for x in range(BAR_W):
            if not _inside(x, y):
                continue
            edge = any(not _inside(x + dx, y + dy) or not (0 <= x + dx < BAR_W and 0 <= y + dy < BAR_H)
                       for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            edge2 = not edge and any(
                not _inside(x + dx, y + dy) for dx, dy in ((2, 0), (-2, 0), (0, 2), (0, -2))
                if 0 <= x + dx < BAR_W and 0 <= y + dy < BAR_H)
            if edge or edge2:
                px[x, y] = INK
            else:
                px[x, y] = WELL
    # Рельсы: светлая линия сверху, тёмная снизу (как фаска).
    for x in range(2, BAR_W - TIP - 1):
        px[x, 2] = RAIL
        px[x, BAR_H - 3] = RAIL_D
    # Окно под заливку — прозрачное (заливку и дно рисует код): вся внутренность полосы
    # от FILL_X0, включая заострённый кончик — при полном HP он закрашивается, как грифель.
    for y in range(FILL_Y0, FILL_Y0 + FILL_H):
        for x in range(FILL_X0, BAR_W):
            if px[x, y] == WELL:
                px[x, y] = CLEAR
    return im


BORDER = (137, 90, 69, 255)    # UIKit.C_BORDER
BORDER_L = (184, 128, 94, 255)
MED_BG_TOP = (72, 48, 62, 255)
MED_BG_BOT = (40, 24, 34, 255)
MED = 26                       # медальон: восьмиугольник MED x MED
MED_CUT = 7
# Бюст героя в медальоне: кадр idle_down сдвигается так, чтобы глаза (между столбцами 45..50,
# строка 33) пришлись в центр по горизонтали и чуть выше центра по вертикали.
BUST_DX = -35                  # x кадра 47.5 (между глаз) -> 12.5 (центр медальона)
BUST_DY = -21                  # строка глаз 33 -> 12
# Рукоять меча за спиной (торчит слева от головы) — эти цвета в бюст не берём.
HILT = {(42, 47, 78), (66, 76, 110)}
HILT_ZONE = (36, 44)           # и навершие/гарда — в этих столбцах кадра выше плеч
HILT_ROWS = (28, 39)


def _in_oct(x: int, y: int, n: int, cut: int) -> bool:
    if not (0 <= x < n and 0 <= y < n):
        return False
    return x + y >= cut and (n - 1 - x) + y >= cut and x + (n - 1 - y) >= cut and (n - 1 - x) + (n - 1 - y) >= cut


def _inset(x: int, y: int, k: int) -> bool:
    """Точка внутри восьмиугольника, ужатого на k пикселей со всех сторон."""
    return _in_oct(x - k, y - k, MED - 2 * k, max(0, MED_CUT - k))


def medallion() -> Image.Image:
    """Восьмиугольный медальон с бюстом героя по центру, бюст обрезан по внутренней кромке."""
    frame = Image.open(HERO_IDLE_DOWN).convert("RGBA").crop((0, 0, 96, 80))
    out = Image.new("RGBA", (MED, MED), CLEAR)
    for y in range(MED):
        for x in range(MED):
            if not _inset(x, y, 0):
                continue
            if not _inset(x, y, 1):
                col = INK
            elif not _inset(x, y, 2):
                col = BORDER_L if y < MED // 2 else BORDER
            elif not _inset(x, y, 3):
                col = INK                                   # внутренний тёмный кант
            else:
                t = y / (MED - 1)
                col = tuple(int(MED_BG_TOP[i] + (MED_BG_BOT[i] - MED_BG_TOP[i]) * t) for i in range(3)) + (255,)
            out.putpixel((x, y), col)
    for y in range(MED):
        for x in range(MED):
            if not _inset(x, y, 3):
                continue
            fx, fy = x - BUST_DX, y - BUST_DY
            if not (0 <= fx < 96 and 0 <= fy < 80):
                continue
            c = frame.getpixel((fx, fy))
            if not c[3]:
                continue
            if c[:3] in HILT:
                continue
            if HILT_ZONE[0] <= fx < HILT_ZONE[1] and HILT_ROWS[0] <= fy < HILT_ROWS[1]                     and (fx < 42 or c[:3] == (146, 161, 185)):
                continue
            out.putpixel((x, y), c)
    return out


def fill_row_ends() -> list:
    """Правая граница заливки (не включительно) по строкам окна — повторяет заострение."""
    im = hp_frame()
    ends = []
    for y in range(FILL_Y0, FILL_Y0 + FILL_H):
        x = FILL_X0
        while x < BAR_W and im.getpixel((x, y))[3] == 0:
            x += 1
        ends.append(x)
    return ends


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    hp_frame().save(OUT / "hud_hp_frame.png")
    medallion().save(OUT / "hud_portrait.png")
    print("saved to", OUT, "| fill:", FILL_X0, FILL_Y0, FILL_H, "| row ends:", fill_row_ends())


if __name__ == "__main__":
    main()
