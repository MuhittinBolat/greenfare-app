"""Karar seslerini üretir (engine/shared/*.wav). Yalnız sesleri değiştirmek için çalıştırılır: python3 engine/sounds.py"""
import math, struct, wave, pathlib
RATE = 44100
OUT = pathlib.Path(__file__).parent / 'shared'
LEAD = .10   # Araç Bluetooth'u sesin başını yutar; nota kısa bir sessizlikten sonra gelir.

def bell(freq, decay, parts):
    """Marimba benzeri yumuşak vuruş: üst sesler ana sesten önce söner."""
    n = int(RATE * decay * 5)
    return [min(1, i / (RATE * .004)) * sum(a * math.exp(-i / RATE / (decay / k ** .7)) * math.sin(2 * math.pi * freq * k * i / RATE) for k, a in parts) for i in range(n)]

def save(name, notes, length, peak=.8):
    buf = [0.0] * int(RATE * length)
    for at, freq, decay, vol, parts in notes:
        for i, v in enumerate(bell(freq, decay, parts), int(RATE * (LEAD + at))):
            if i < len(buf): buf[i] += v * vol
    fade = int(RATE * .05)
    for i in range(fade): buf[-1 - i] *= i / fade
    top = max(map(abs, buf)) or 1
    with wave.open(str(OUT / f'{name}.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', round(v / top * peak * 32767)) for v in buf))

BRIGHT = [(1, 1), (2, .35), (4, .12)]
WARM = [(1, 1), (2, .55), (3, .30)]   # Alçak notalar telefon hoparlöründe üst seslerle duyulur.
save('good', [(0, 783.99, .10, .8, BRIGHT), (.11, 1174.66, .16, 1, BRIGHT)], .75)      # Yükselen iki nota: iyi
save('bad', [(0, 523.25, .08, 1, WARM), (.13, 349.23, .14, 1, WARM)], .70)             # Alçalan iki nota: geç
save('fair', [(0, 659.26, .14, 1, BRIGHT)], .60)                                       # Tek nota: karta bak
save('stop', [(0, 659.26, .12, 1, WARM), (.20, 523.25, .12, 1, WARM), (.40, 392.00, .20, 1, WARM)], 1.2)   # Alçalan üç nota: okuma durdu
save('silence', [], .1)
