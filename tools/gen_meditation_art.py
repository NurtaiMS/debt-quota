"""Кадры медитации героя (вид спереди), собранные из его же спрайтов Adventurer.

  Sprites/Adventurer/STYLED/MEDITATE/meditate_down.png — 6 кадров 96x80 в строку:
    0 — стоит (idle_down, кадр 0)
    1 — опускается (death_down, кадр 1: голова склонена)
    2 — на коленях, глаза открыты
    3 — на коленях, глаза прикрыты
    4 — на коленях, глаза закрыты
    5 — то же, вдох (плечи и голова на 1px выше)

Поза «на коленях»: торс idle_down, опущенный на KNEEL_DROP пикселей, + колени из
death_down (кадр 2) — так голова остаётся поднятой и видно, как герой закрывает глаза.
Анимации из этих кадров собирает meditation.gd.

Запуск: python tools/gen_meditation_art.py
"""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
HERO = ROOT / "Sprites" / "Adventurer" / "STYLED"
OUT = HERO / "MEDITATE"

FW, FH = 96, 80
KNEEL_DROP = 10        # насколько ниже торс на коленях (совпадает с death_down, кадр 2)
TORSO_LAST_ROW = 47    # последняя строка idle, которая переносится (кисти у бёдер)
KNEE_FIRST_ROW = 58    # с этой строки death_down/2 — колени на земле
BREATH_ROWS = 49       # на вдохе приподнимаются голова, плечи и грудь (строки выше этой; руки ниже)

SKIN = (230, 156, 105, 255)
SKIN_SHADE = (191, 111, 74, 255)
LASH = (57, 31, 33, 255)           # ресницы закрытых глаз — цвет тёмных волос
# Глаза на кадре idle_down (строка 33): белки и радужки.
EYE_ROW = 33
EYE_WHITE = (45, 50)
EYE_IRIS = (46, 49)


def frame(path: Path, i: int) -> Image.Image:
    return Image.open(path).convert("RGBA").crop((FW * i, 0, FW * i + FW, FH))


def kneel(idle: Image.Image, knees: Image.Image) -> Image.Image:
    out = Image.new("RGBA", (FW, FH), (0, 0, 0, 0))
    torso = idle.crop((0, 0, FW, TORSO_LAST_ROW + 1))
    out.alpha_composite(torso, (0, KNEEL_DROP))
    out.alpha_composite(knees.crop((0, KNEE_FIRST_ROW, FW, FH)), (0, KNEE_FIRST_ROW))
    return out


def eyes(img: Image.Image, state: str, row: int) -> Image.Image:
    """state: open | half | closed. row — строка глаз в этом кадре."""
    img = img.copy()
    if state == "open":
        return img
    for x in EYE_WHITE + EYE_IRIS:
        img.putpixel((x, row), SKIN)
    if state == "half":
        # Веки опущены наполовину: остался тёмный край радужки.
        for x in EYE_IRIS:
            img.putpixel((x, row), LASH)
        return img
    # Закрыты: ресницы-«дуги» вниз, по 2 пикселя на глаз, под ними тень.
    for a, b in (EYE_WHITE[0], EYE_IRIS[0]), (EYE_IRIS[1], EYE_WHITE[1]):
        img.putpixel((a, row), LASH)
        img.putpixel((b, row), LASH)
    return img


def breathe(img: Image.Image) -> Image.Image:
    """Вдох: всё выше BREATH_ROWS — на 1px вверх (строка на границе растягивается)."""
    out = img.copy()
    top = img.crop((0, 1, FW, BREATH_ROWS + 1))   # строки 1..BREATH_ROWS -> 0..BREATH_ROWS-1
    clear = Image.new("RGBA", (FW, BREATH_ROWS), (0, 0, 0, 0))
    out.paste(clear, (0, 0))
    out.paste(top, (0, 0))
    return out


def main() -> None:
    idle = frame(HERO / "IDLE" / "idle_down.png", 0)
    crouch = frame(HERO / "DEATH" / "death_down.png", 1)
    knees = frame(HERO / "DEATH" / "death_down.png", 2)
    k = kneel(idle, knees)
    row = EYE_ROW + KNEEL_DROP
    closed = eyes(k, "closed", row)
    frames = [idle, crouch, eyes(k, "open", row), eyes(k, "half", row), closed, breathe(closed)]
    sheet = Image.new("RGBA", (FW * len(frames), FH), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        sheet.paste(f, (FW * i, 0))
    OUT.mkdir(parents=True, exist_ok=True)
    sheet.save(OUT / "meditate_down.png")
    print("saved", OUT / "meditate_down.png")


if __name__ == "__main__":
    main()
