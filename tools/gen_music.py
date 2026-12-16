"""Музыка главного меню SUNSTONE: «спокойный закат».
  Audio/music_loop.wav — 22050 Гц, 16 бит, моно, ~55 с, бесшовная петля
  (GameState ставит loop_mode = LOOP_FORWARD и крутит её только в главном меню).

Настроение: тёплый вечер над островом, лёгкая грусть (долг), без ударных.
Темп 70 BPM, 4/4, 16 тактов = 8 аккордов по 2 такта:
  Fmaj7 — Em7 — Dm7 — Cmaj7 — Fmaj7 — Em7 — Dm7 — G  (и снова Fmaj7).
Слои:
  пэд       — аккорд из мягких синусов с расстройкой, медленная атака, длинный хвост;
  бас       — корень аккорда, два мягких удара на блок;
  шкатулка  — мелодия «музыкальной шкатулки»: синус + колокольные обертоны, затухание;
  реверб    — Шрёдер (4 гребёнки + 2 всепропускающих), считается по двойной петле,
              поэтому хвосты из конца переходят в начало — шва нет.
Запуск: python tools/gen_music.py
"""
import wave
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Audio" / "music_loop.wav"
RATE = 22050
BPM = 70
BEAT = 60.0 / BPM
BLOCK_BEATS = 8                     # 2 такта на аккорд
CHORDS = [  # MIDI: корень баса, ноты пэда
    (41, (53, 57, 60, 64)),   # Fmaj7
    (40, (52, 55, 59, 62)),   # Em7
    (38, (50, 53, 57, 60)),   # Dm7
    (36, (48, 52, 55, 59)),   # Cmaj7
    (41, (53, 57, 60, 64)),   # Fmaj7
    (40, (52, 55, 59, 62)),   # Em7
    (38, (50, 53, 57, 60)),   # Dm7
    (43, (50, 55, 59, 62)),   # G
]
# Мелодия: по блокам (доля начала, MIDI, длительность в долях).
MELODY = [
    [(0, 76, 2), (2, 72, 1), (3, 69, 1), (4, 77, 3), (7, 76, 1)],
    [(0, 74, 2), (2, 71, 1), (3, 67, 1), (4, 71, 2), (6, 74, 2)],
    [(0, 72, 2), (2, 69, 1), (3, 65, 1), (4, 69, 3), (7, 72, 1)],
    [(0, 71, 3), (3, 67, 1), (4, 64, 4)],
    [(0, 81, 2), (2, 79, 1), (3, 77, 1), (4, 76, 2), (6, 72, 2)],
    [(0, 79, 2), (2, 76, 1), (3, 74, 1), (4, 71, 4)],
    [(0, 77, 2), (2, 76, 1), (3, 74, 1), (4, 72, 2), (6, 74, 2)],
    [(0, 74, 3), (3, 71, 1), (4, 67, 4)],
]
LENGTH = len(CHORDS) * BLOCK_BEATS * BEAT
N = int(round(LENGTH * RATE))


def hz(midi: float) -> float:
    return 440.0 * 2 ** ((midi - 69) / 12)


def place(buf: np.ndarray, start: float, sig: np.ndarray) -> None:
    """Добавить звук с переносом хвоста через конец петли в её начало.
    Последние 60 мс каждой ноты плавно гасятся: обрезанный хвост дал бы щелчок."""
    fade = min(sig.size, int(0.06 * RATE))
    sig = sig.copy()
    sig[-fade:] *= np.linspace(1.0, 0.0, fade) ** 2
    i0 = int(start * RATE) % N
    idx = (np.arange(sig.size) + i0) % N
    np.add.at(buf, idx, sig)


def pad_note(freq: float, dur: float) -> np.ndarray:
    release = 4.0
    t = np.arange(int((dur + release) * RATE)) / RATE
    env = np.minimum(t / 1.4, 1.0)                                  # медленная атака
    env *= np.where(t < dur, 1.0, np.exp(-(t - dur) / 0.7))         # длинный хвост
    sig = (np.sin(2 * np.pi * freq * t) + np.sin(2 * np.pi * freq * 1.003 * t)
           + 0.25 * np.sin(2 * np.pi * freq * 2.0 * t + 0.4))
    tremolo = 1.0 + 0.06 * np.sin(2 * np.pi * 0.25 * t)
    return sig * env * tremolo


def bass_note(freq: float, dur: float) -> np.ndarray:
    t = np.arange(int((dur + 3.0) * RATE)) / RATE
    env = np.minimum(t / 0.02, 1.0) * np.exp(-t / 1.6)
    return (np.sin(2 * np.pi * freq * t) + 0.18 * np.sin(2 * np.pi * freq * 2 * t)) * env


def box_note(freq: float, dur: float) -> np.ndarray:
    tau = 0.7 + 0.35 * dur
    t = np.arange(int((dur + 4.0) * RATE)) / RATE
    env = np.minimum(t / 0.006, 1.0) * np.exp(-t / tau)
    sig = (np.sin(2 * np.pi * freq * t)
           + 0.28 * np.sin(2 * np.pi * freq * 2.0 * t) * np.exp(-t / (tau * 0.5))
           + 0.10 * np.sin(2 * np.pi * freq * 3.0 * t) * np.exp(-t / (tau * 0.3))
           + 0.05 * np.sin(2 * np.pi * freq * 4.17 * t) * np.exp(-t / 0.15))
    return sig * env


def comb(x: np.ndarray, d: int, g: float) -> np.ndarray:
    y = np.zeros_like(x)
    for s in range(0, x.size, d):
        e = min(s + d, x.size)
        y[s:e] = x[s:e] + (g * y[s - d:e - d] if s >= d else 0.0)
    return y


def allpass(x: np.ndarray, d: int, g: float) -> np.ndarray:
    y = np.zeros_like(x)
    for s in range(0, x.size, d):
        e = min(s + d, x.size)
        xd = x[s - d:e - d] if s >= d else 0.0
        yd = y[s - d:e - d] if s >= d else 0.0
        y[s:e] = -g * x[s:e] + xd + g * yd
    return y


def reverb(dry: np.ndarray) -> np.ndarray:
    # Две петли подряд: хвост первой входит во вторую — берём вторую (бесшовно).
    x = np.concatenate([dry, dry])
    wet = sum(comb(x, d, 0.8) for d in (778, 808, 745, 711)) / 4
    for d in (278, 112):
        wet = allpass(wet, d, 0.5)
    # Мягкий фильтр: реверб без «песка».
    out = np.empty_like(wet)
    acc = 0.0
    a = 0.35
    for s in range(0, wet.size, 4096):        # блочный однополюсный фильтр
        seg = wet[s:s + 4096]
        res = np.empty_like(seg)
        for i in range(seg.size):
            acc += (seg[i] - acc) * a
            res[i] = acc
        out[s:s + 4096] = res
    return out[dry.size:]


def render() -> np.ndarray:
    pad = np.zeros(N)
    bass = np.zeros(N)
    box = np.zeros(N)
    block = BLOCK_BEATS * BEAT
    for b, (root, notes) in enumerate(CHORDS):
        t0 = b * block
        for m in notes:
            place(pad, t0, pad_note(hz(m), block - 0.2))
        place(bass, t0, bass_note(hz(root), BEAT * 3))
        place(bass, t0 + 4 * BEAT, bass_note(hz(root), BEAT * 3) * 0.7)
        for beat, m, d in MELODY[b]:
            place(box, t0 + beat * BEAT, box_note(hz(m), d * BEAT))
    dry = pad * 0.055 + bass * 0.22 + box * 0.16
    return dry + reverb(dry) * 0.45


def main() -> None:
    mix = render()
    mix = np.tanh(mix / np.max(np.abs(mix)) * 1.05) * 0.8
    OUT.parent.mkdir(parents=True, exist_ok=True)
    data = (np.clip(mix, -1.0, 1.0) * 32767).astype("<i2").tobytes()
    with wave.open(str(OUT), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)
    print("saved", OUT, f"{LENGTH:.1f}s")


if __name__ == "__main__":
    main()
