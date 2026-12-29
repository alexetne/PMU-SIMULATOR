"""Rebuild the original café sound bank with Python's standard library."""

import math
from pathlib import Path
import random
import struct
import wave

RATE = 44_100
OUTPUT = Path(__file__).resolve().parents[1] / "game/assets/audio"
PEAK = round(32767 * 10 ** (-3 / 20))
OVERLAP = RATE  # One second of extra material for the equal-power splice.


def frames(seconds):
    return round(seconds * RATE)


def envelope(t, duration, attack, release):
    return min(1, t / attack, (duration - t) / release)


class Clip:
    def __init__(self, name, seconds, loop=False):
        self.name = name
        self.rng = random.Random(name)
        self.loop = loop
        self.samples = [0.0] * (frames(seconds) + (OVERLAP if loop else 0))

    def tone(self, start, duration, pitch, gain, decay, attack=.002, bend=0, vibrato=0):
        """Exponential ring or sustained note, with a short initial pitch glide."""
        offset = frames(start)
        phase = 0.0
        for i in range(min(frames(duration), len(self.samples) - offset)):
            t = i / RATE
            env = envelope(t, duration, attack, min(.09, duration / 4))
            self.samples[offset + i] += gain * env * math.exp(-t / decay) * math.sin(phase)
            freq = pitch + bend * math.exp(-50 * t) + vibrato * math.sin(32 * t)
            phase += math.tau * freq / RATE

    def noise(self, start, duration, low, high, gain, attack, release, flutter=0):
        """Band-limit white noise and modulate its level with random smooth swells."""
        offset = frames(start)
        rng = self.rng
        bass = mid = smooth = 0.0
        a = 1 - math.exp(-math.tau * low / RATE)
        b = 1 - math.exp(-math.tau * high / RATE)
        prev = target = 1.0
        period = frames(1 / flutter) if flutter else len(self.samples) + 1
        for i in range(min(frames(duration), len(self.samples) - offset)):
            if flutter and i % period == 0:
                prev, target = target, rng.uniform(.35, 1.35)
            level = prev + (target - prev) * (i % period) / period
            mid += b * (rng.uniform(-1, 1) - mid)
            smooth += b * (mid - smooth)
            bass += a * (smooth - bass)
            env = envelope(i / RATE, duration, attack, release)
            self.samples[offset + i] += gain * env * level * (smooth - bass)

    def strike(self, start, pitch, gain, decay, partials):
        """Inharmonic modes of a struck object. Higher modes die away faster."""
        for ratio, weight in partials:
            life = decay / math.sqrt(ratio)
            self.tone(start, 6 * life, pitch * ratio, gain * weight, life)
        self.noise(start, .022, 420, 5400, gain * 1.4, .001, .021)

    def save(self):
        data = self.samples
        if self.loop:
            tail = data[-OVERLAP:]
            data = data[:-OVERLAP]
            for i, sample in enumerate(tail):
                angle = math.pi * .5 * i / (OVERLAP - 1)
                data[i] = sample * math.cos(angle) + data[i] * math.sin(angle)
        else:
            # Catch any short resonances truncated by the clip boundary.
            fade = min(frames(.025), len(data) // 4)
            for i in range(fade):
                data[-1 - i] *= i / fade
        scale = PEAK / max(map(abs, data))
        pcm = [round(s * scale) for s in data]
        if self.loop:
            # Rotate within the splice to put a flat sample pair at the file boundary.
            cut = min(range(1, OVERLAP), key=lambda i: abs(pcm[i] - pcm[i - 1]))
            pcm = pcm[cut:] + pcm[:cut]
        with wave.open(str(OUTPUT / (self.name + ".wav")), "wb") as wav:
            wav.setparams((1, 2, RATE, len(pcm), "NONE", "not compressed"))
            wav.writeframes(struct.pack(f"<{len(pcm)}h", *pcm))
        print(f"{self.name:24} {len(pcm) / RATE:5.2f} s")


WOOD = [(1, 1), (1.63, .51), (2.76, .27), (4.1, .14)]
METAL = [(1, 1), (2.04, .33), (2.71, .22), (4.22, .1)]
BELL = [(1, 1), (1.006, .36), (1.5, .26), (2.02, .44), (2.89, .14), (4.17, .08)]


def cafe():
    c = Clip("coffee_brew", 2.25)
    c.strike(0, 186, .23, .037, WOOD)
    c.tone(.02, 1.64, 99, .09, 3, .08, -16, 1.2)
    c.tone(.02, 1.64, 198, .035, 3, .08, -32, 2.4)
    c.noise(.04, 1.8, 320, 1900, .74, .26, .43, 16)
    c.noise(.28, 1.95, 1600, 6500, .59, .25, .76, 8)
    c.strike(1.65, 280, .16, .025, METAL)
    c.save()

    c = Clip("cup_clink", .54)
    ceramic = [(1, 1), (1.53, .42), (2.37, .22), (3.18, .07)]
    c.strike(0, 1150, .62, .065, ceramic)
    c.strike(.046, 1410, .34, .087, ceramic)
    c.tone(0, .14, 326, .3, .027)
    c.save()

    c = Clip("cash_register", 1.42)
    c.strike(0, 172, .65, .041, WOOD)
    for i in range(6):
        c.strike(.047 + i * .016, 734 + i * 44, .16, .009, METAL)
    c.noise(.04, .25, 160, 2400, .83, .045, .15)
    c.strike(.145, 1320, .48, .25, BELL)
    c.strike(.26, 123, .42, .047, WOOD)
    c.save()

    c = Clip("door_bell", 1.74)
    for start, pitch, gain in [(0, 988, .59), (.132, 784, .46), (.319, 989, .24)]:
        c.strike(start, pitch, gain, .31, BELL)
    c.save()

    c = Clip("day_end_bell", 3.4)
    c.strike(0, 392, .45, .68, BELL)
    c.tone(.005, 3.3, 196, .29, .75, .02)
    c.tone(.01, 2.8, 466, .12, .48, .01)
    c.save()


def actions():
    c = Clip("footstep_wood", .32)
    c.noise(0, .19, 85, 680, 2.4, .012, .15, 26)
    c.tone(0, .24, 86, .32, .044, .006, 65)
    c.strike(.015, 158, .17, .035, WOOD)
    c.noise(.086, .18, 620, 2800, .27, .03, .14)
    c.save()

    c = Clip("pickup_item", .26)
    c.noise(0, .23, 240, 1450, 1, .117, .113)
    c.tone(.083, .17, 253, .31, .038, .006, -122)
    c.strike(.1, 424, .074, .022, WOOD)
    c.save()

    c = Clip("place_furniture", .54)
    for start, pitch, gain in [(0, 114, .7), (.049, 143, .46), (.132, 103, .23)]:
        c.strike(start, pitch, gain, .065, WOOD)
        c.noise(start, .113, 70, 760, gain * 3, .003, .11)
    c.tone(0, .42, 64, .48, .077, .009, 38)
    c.save()

    c = Clip("clean_scrub", .78)
    for start, cutoff in [(0, 3700), (.35, 2650)]:
        c.noise(start, .392, 860, cutoff, .8, .164, .212, 43)
        c.noise(start, .41, 280, 840, 1, .201, .205, 18)
    c.save()

    c = Clip("machine_breakdown", .95)
    for i, start in enumerate([0, .146, .256, .443]):
        c.tone(start, .14, 143 - i * 26, .47, .049, .004, 93)
        c.noise(start, .117, 240, 2000, 1.5, .008, .091, 37)
    c.strike(.594, 96, .64, .071, WOOD)
    c.strike(.623, 482, .17, .058, METAL)
    c.save()

    c = Clip("repair_wrench", .76)
    for start in [0, .315]:
        for i in range(6):
            c.strike(start + .023 * i + .002 * i * i, 1370 + 51 * i, .22, .012, METAL)
        c.strike(start + .21, 472, .36, .033, METAL)
    c.save()

    c = Clip("ui_click", .075)
    c.tone(0, .07, 810, .44, .012, .0015, 400)
    c.tone(0, .042, 1620, .12, .008, .001, 800)
    c.noise(0, .012, 1500, 5100, .36, .001, .011)
    c.save()


def rewards():
    c = Clip("race_fanfare", 1.26)
    for start, pitch, length in [(0, 440, .19), (.18, 554.37, .16), (.34, 493.88, .16),
                                 (.5, 659.26, .66), (.51, 440, .62), (.52, 329.63, .61)]:
        for n, gain in enumerate([.52, .31, .17, .08, .036], 1):
            c.tone(start, length, pitch * n, gain, 1.25 / n, .031, -13 * n, 1.7 * n)
    c.save()

    c = Clip("quest_complete", 1.73)
    for i, pitch in enumerate([392, 493.88, 587.33, 880, 1174.66]):
        c.tone(.076 * i, 1.39, pitch, .41, .32, .018)
        c.tone(.076 * i, .93, pitch * 2.003, .11, .143, .009)
    c.save()


def ambience():
    c = Clip("crowd_murmur_loop", 12, loop=True)
    c.noise(0, 13, 135, 720, .85, .1, .1, 3)
    # Stagger small groups of voiced syllables over the diffuse background.
    # Two changing formants suggest conversation without intelligible words.
    for pitch in (112, 137, 151, 174, 193, 221, 246):
        start = c.rng.random()
        while start < 13:
            for _ in range(c.rng.randint(3, 8)):
                length = c.rng.uniform(.16, .41)
                freq = pitch * c.rng.uniform(.87, 1.16)
                bend = freq * c.rng.uniform(-.13, .15)
                f1, f2 = c.rng.choice([(430, 1250), (600, 980), (340, 1700), (750, 1360)])
                gain = c.rng.uniform(.022, .065)
                for n in range(1, 10):
                    hz = freq * n
                    weight = .48 / n + math.exp(-((hz - f1) / 160) ** 2)
                    weight += .29 * math.exp(-((hz - f2) / 210) ** 2)
                    c.tone(start, length, hz, gain * weight, .46, .06, bend * n, 2 * n)
                start += length * .82
            start += c.rng.uniform(.24, 1.1)
    c.save()

    c = Clip("rain_ambience_loop", 11, loop=True)
    c.noise(0, 12, 340, 5400, .44, .1, .1, 1)
    c.noise(0, 12, 110, 1250, .96, .1, .1, 2)
    for _ in range(1150):
        start = c.rng.uniform(0, 12)
        pitch = c.rng.uniform(620, 3800)
        gain = c.rng.uniform(.016, .12) * (2.1 if c.rng.random() < .08 else 1)
        c.noise(start, .034, pitch / 2, pitch * 2, gain * 4, .001, .033)
        c.tone(start, .038, pitch, gain, .007, .001, -pitch * .49)
    c.save()

    c = Clip("village_street_loop", 13, loop=True)
    c.noise(0, 14, 49, 480, 1.28, .1, .1, .65)
    c.noise(0, 14, 680, 3200, .18, .1, .1, 1.3)
    c.noise(1.2, 10.7, 42, 145, 2.18, 4.7, 5.96, .53)
    c.noise(4.3, 4.8, 300, 4100, .13, 2, 2.8, 5)
    c.save()


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    cafe()
    actions()
    rewards()
    ambience()
