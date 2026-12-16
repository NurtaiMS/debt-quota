"""Звуки природы для хаба (остров): бесшовная петля, 22050 Гц, 16 бит, моно.
  Audio/hub_birds.wav — щебет птиц: короткие трели из быстрых свистов в разных местах петли
hub.gd крутит её днём: к вечеру птицы затихают, ночью молчат.
Хвосты звуков переносятся через конец петли в её начало — шва не слышно.
Запуск: python tools/gen_ambience.py
"""
import math
import random
import struct
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Audio"
RATE = 22050


def save(name: str, buf: list, gain: float) -> None:
    peak = max(abs(x) for x in buf) or 1.0
    with wave.open(str(OUT / name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, x / peak * gain)) * 32767)) for x in buf))
    print("saved", name, f"{len(buf) / RATE:.1f}s")


def birds(seconds: float = 24.0) -> list:
    n = int(RATE * seconds)
    rnd = random.Random(5)
    buf = [0.0] * n

    def chirp(start: float, f0: float, f1: float, dur: float, amp: float) -> None:
        i0 = int(start * RATE)
        ph = 0.0
        m = int(dur * RATE)
        for k in range(m):
            x = k / m
            f = f0 + (f1 - f0) * math.sin(x * math.pi * 0.5)
            ph += 2 * math.pi * f / RATE
            env = math.sin(math.pi * x) ** 1.5
            buf[(i0 + k) % n] += math.sin(ph) * env * amp

    # Несколько «птиц» со своими манерами: трель, свист вверх, двойной щебет.
    t = 0.3
    while t < seconds:
        kind = rnd.choice(("trill", "whistle", "double", "trill"))
        amp = rnd.uniform(0.35, 1.0)        # далеко/близко
        base = rnd.uniform(2600, 4200)
        if kind == "trill":
            for j in range(rnd.randint(4, 9)):
                chirp(t + j * 0.075, base, base * rnd.uniform(1.15, 1.35), 0.055, amp)
            t += rnd.uniform(1.2, 3.0)
        elif kind == "whistle":
            chirp(t, base * 0.7, base * 1.25, 0.22, amp * 0.8)
            chirp(t + 0.3, base * 1.2, base * 0.8, 0.18, amp * 0.7)
            t += rnd.uniform(1.5, 3.5)
        else:
            for j in range(2):
                chirp(t + j * 0.16, base * 1.3, base * 0.9, 0.09, amp)
            t += rnd.uniform(1.0, 2.5)
    return buf


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    save("hub_birds.wav", birds(), 0.7)


if __name__ == "__main__":
    main()
