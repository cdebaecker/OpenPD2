"""A YM2203 (OPN) in numpy: the registers of a tune in, its parts' sound out (adv_fm.py's .CMD).

Three FM parts of 4 operators and three square waves with a noise generator. Written from the
chip's documented workings; the numbers it was measured to have (envelope steps, detune, the
square waves' levels) as in Aaron Giles' ymfm (BSD): checked
against a plain step by step chip.
Not done, for no tune uses them: SSG-EG, the CSM mode, part 3's separate pitches, the square
waves' hardware envelope. A FM sample is 72 clocks; a square wave's step 16.
"""
import math

import numpy as np

LOGSIN = [round(-math.log2(math.sin((min(i & 255, 255) + 0.5) * math.pi / 512)) * 256) for i in range(256)]
EXP = [round(2 ** (1 - (i + 1) / 256) * 1024) for i in range(256)]
# a phase (10 bits) -> its log level, + 2000h for the wave's lower half
SINE = np.array([LOGSIN[i & 255 if not i & 256 else 255 - (i & 255)] | (0x2000 if i & 512 else 0) for i in range(1024)], np.int32)
# a level (+ 2000h: negative) -> the operator's 14 bits
WAVE = np.array([((EXP[i & 255] << 2) >> (i >> 8 & 31)) * (1 if i < 0x2000 else -1) for i in range(0x4000)], np.int32)

STEPS = ([(0,) * 8] * 2 + [(0, 1) * 4] * 4 + [(0, 1, 1, 1) * 2] * 2
         + [(0, 1) * 4, (0, 1, 0, 1, 1, 1, 0, 1), (0, 1, 1, 1) * 2, (0, 1, 1, 1, 1, 1, 1, 1)] * 10
         + [s for m in (1, 2, 4) for s in ((m,) * 8, (m, m, m, 2 * m) * 2, (m, 2 * m) * 4, (m, 2 * m, 2 * m, 2 * m) * 2)]
         + [(8,) * 8] * 4)
STEPS = np.array(STEPS, np.int32)
DETUNE = [[0] * 32,
          [0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 6, 6, 7, 8, 8, 8, 8],
          [1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 6, 6, 7, 8, 8, 9, 10, 11, 12, 13, 14, 16, 16, 16, 16],
          [2, 2, 2, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 6, 6, 7, 8, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 20, 22, 22, 22, 22]]
SSG_LEVEL = [0, 141, 222, 306, 441, 585, 836, 1112, 1595, 2146, 3081, 4135, 6006, 8155, 11976, 16382]
OFF, ATTACK, DECAY, SUSTAIN, RELEASE = 0, 1, 2, 3, 4


def keycode(freq):
    f, b = freq & 0x7FF, freq >> 11 & 7
    return b << 2 | (0, 0, 0, 0, 0, 0, 0, 1, 2, 3, 3, 3, 3, 3, 3, 3)[f >> 7]


class Operator:
    """its envelope and phase, worked out a stretch between two changes at a time"""

    def __init__(self, n):
        self.att, self.phase = np.full(n, 1023, np.int16), np.zeros(n, np.int16)
        self.state, self.level = RELEASE, 1023
        self.acc, self.on = 0, False
        self.r = {k: 0 for k in (0x30, 0x40, 0x50, 0x60, 0x70, 0x80)}

    def rate(self, kc, base):
        return min(base + (kc >> (3 - (self.r[0x50] >> 6))), 63) if base else 0

    def rates(self, kc):
        r = self.r
        return {ATTACK: self.rate(kc, 2 * (r[0x50] & 31)), DECAY: self.rate(kc, 2 * (r[0x60] & 31)),
                SUSTAIN: self.rate(kc, 2 * (r[0x70] & 31)), RELEASE: self.rate(kc, 4 * (r[0x80] & 15) + 2)}

    def key(self, on, kc):
        if on and not self.on:
            self.acc, self.state = 0, ATTACK
            if self.rates(kc)[ATTACK] >= 62:
                self.level, self.state = 0, DECAY
        elif self.on and not on:
            self.state = RELEASE
        self.on = on

    def sustain(self):
        sl = self.r[0x80] >> 4
        return 0x3E0 if sl == 15 else sl << 5

    def run(self, a, b, freq):
        """samples a .. b - 1 at a pitch"""
        kc = keycode(freq)
        dt, mul = self.r[0x30] >> 4 & 7, self.r[0x30] & 15
        s = ((freq & 0x7FF) << (freq >> 11 & 7)) >> 1
        s = s + (-1 if dt & 4 else 1) * DETUNE[dt & 3][kc] & 0x1FFFF
        s = s * mul if mul else s >> 1
        self.phase[a:b] = (self.acc + s * np.arange(b - a, dtype=np.int64) & 0xFFFFF) >> 10
        self.acc = self.acc + s * (b - a) & 0xFFFFF
        # the envelope: a step every third sample
        at, rates = a, self.rates(kc)
        while at < b:
            t = -(-at // 3)                            # the next step
            if t * 3 >= b:
                self.att[at:b] = self.level
                return
            self.att[at:t * 3] = self.level
            at = t * 3
            if self.state == DECAY and self.level >= self.sustain():
                self.state = SUSTAIN
            rate = rates[self.state]
            if rate < 2 or self.state != ATTACK and self.level >= 1023:
                self.att[at:b] = self.level
                return
            n = (b - 1) // 3 - t + 1                   # the steps to go in the stretch
            c = np.arange(t, t + n, dtype=np.int64)
            sh = max(11 - (rate >> 2), 0)
            inc = np.where(c & (1 << sh) - 1, 0, STEPS[rate][c >> sh & 7])
            if self.state == ATTACK:
                lv, v = [], self.level
                for i in inc.tolist():
                    if i:
                        v += ~v * i >> 4
                        if v <= 0:
                            v = 0
                    lv.append(v)
                    if v == 0:
                        self.state = DECAY
                        break
                lv = np.array(lv, np.int64)
            else:
                lv = self.level + np.cumsum(inc)
                if self.state == DECAY:
                    k = int(np.searchsorted(lv, self.sustain()))
                    if k < n:
                        lv, self.state = lv[:k + 1], SUSTAIN
                lv = np.minimum(lv, 1023)
            self.level = int(lv[-1])
            end = min(at + 3 * len(lv), b)
            self.att[at:end] = np.repeat(lv, 3)[:end - at]
            at = end


def fm_part(events, n):
    """a FM part's n samples (14 bits); events: [(sample, register - its part's number, value)],
    28h: the key bits"""
    ops = [Operator(n) for _ in range(4)]              # (in the registers' order: 1, 3, 2, 4)
    tl = [np.zeros(n, np.int16) for _ in range(4)]
    alg = np.zeros(n, np.uint8)
    freq = latch = at = last = fb = 0

    def upto(e):
        nonlocal at
        if e > at:
            for k, o in enumerate(ops):
                o.run(at, e, freq)
                tl[k][at:e] = (o.r[0x40] & 0x7F) << 3
            alg[at:e] = fb
            at = e
    for s, r, v in events:
        s = min(s, n)
        g = r & 0xF0
        if r == 0x28:
            upto(s)
            for k, bit in enumerate((4, 6, 5, 7)):
                ops[k].key(bool(v >> bit & 1), keycode(freq))
        elif 0x30 <= r < 0x90:
            o = ops[r >> 2 & 3]
            if o.r[g] != v:
                upto(s)
                o.r[g] = v
        elif r == 0xA4:
            latch = v & 0x3F
        elif r == 0xA0:
            f = latch << 8 | v
            if f != freq:
                upto(s)
                freq = f
        elif r == 0xB0:
            if fb != v & 0x3F:
                upto(s)
                fb = v & 0x3F
    upto(n)
    env = [np.minimum(o.att + t, 1023) for o, t in zip(ops, tl)]
    ph = [o.phase for o in ops]
    del tl, ops

    def op(k, a, b, mod=0):
        return WAVE[SINE[ph[k][a:b] + mod & 1023] + (env[k][a:b].astype(np.int32) << 2)]
    out = np.zeros(n, np.int32)
    first = np.zeros(n, np.int32)
    # operator 1 hears its own last two samples: one at a time
    cuts = sorted({0, n, *(np.flatnonzero(np.diff(alg)) + 1).tolist(), *range(0, n, 1 << 18)})   # (in pieces: memory)
    f0 = f1 = 0
    wave, sine = WAVE.tolist(), SINE.tolist()
    for a, b in zip(cuts, cuts[1:]):
        if a == b:
            continue
        w = int(alg[a])
        f, con = w >> 3, w & 7
        if f == 0:
            first[a:b] = op(0, a, b)
            f0, f1 = int(first[b - 2]) if b - a > 1 else f1, int(first[b - 1])
        else:
            sh, res = 10 - f, []
            put = res.append
            for p, e in zip(ph[0][a:b].tolist(), (env[0][a:b].astype(np.int32) << 2).tolist()):
                x = wave[sine[p + (f0 + f1 >> sh) & 1023] + e]
                f0, f1 = f1, x
                put(x)
            first[a:b] = res
        o1 = first[a:b]
        # (k: 1 is the third operator, 2 the second)
        if con == 0:
            y = op(3, a, b, op(1, a, b, op(2, a, b, o1 >> 1) >> 1) >> 1)
        elif con == 1:
            y = op(3, a, b, op(1, a, b, o1 + op(2, a, b) >> 1) >> 1)
        elif con == 2:
            y = op(3, a, b, o1 + op(1, a, b, op(2, a, b) >> 1) >> 1)
        elif con == 3:
            y = op(3, a, b, op(2, a, b, o1 >> 1) + op(1, a, b) >> 1)
        elif con == 4:
            y = op(2, a, b, o1 >> 1) + op(3, a, b, op(1, a, b) >> 1)
        elif con == 5:
            y = op(2, a, b, o1 >> 1) + op(1, a, b, o1 >> 1) + op(3, a, b, o1 >> 1)
        elif con == 6:
            y = op(2, a, b, o1 >> 1) + op(1, a, b) + op(3, a, b)
        else:
            y = o1 + op(2, a, b) + op(1, a, b) + op(3, a, b)
        out[a:b] = y
    return out


def noise(periods, n):
    """the noise generator's bit at each of n steps; periods: [(step, period)], the first at 0"""
    at, last = [0], 0                                  # the steps it shifts at
    for (a, p), (b, _) in zip(periods, periods[1:] + [(n, 0)]):
        p = 2 * max(p & 31, 1)
        k = range(max(last + p, a), min(b, n), p)
        if len(k):
            at.extend(k)
            last = k[-1]
    x, bits = 1, []
    for _ in at:
        bits.append(x & 1)
        x = x >> 1 | ((x ^ x >> 3) & 1) << 16
    return np.repeat(np.array(bits, np.uint8), np.diff(np.array(at + [n])))


def square_part(events, hiss, n):
    """a square wave's n steps (0 to its level, taken around its middle), its noise with it;
    events: [(step, what, value)]: 0 / 1 the period's low / high byte, 7 (tone off, noise off), 8 the level"""
    out = np.zeros(n, np.float32)
    lo = hi = lv = at = count = high = 0
    off = (1, 1)
    for s, r, v in events + [(n, None, 0)]:
        s = min(s, n)
        if s > at:
            p = max(lo | (hi & 15) << 8, 1)
            if count >= p:
                high, count = high ^ 1, 0
            if lv and off != (1, 1):
                w = np.ones(s - at, np.uint8)
                if not off[0]:
                    w = (high + (count + np.arange(s - at, dtype=np.int64)) // p & 1).astype(np.uint8)
                if not off[1]:
                    w &= hiss[at:s]
                out[at:s] = (w - 0.5) * SSG_LEVEL[lv]
            k = (count + s - at - 1) // p              # (its last step may stand at the period's end)
            high, count = high + k & 1, count + s - at - k * p
            at = s
        if r == 0:
            lo = v
        elif r == 1:
            hi = v
        elif r == 7:
            off = v
        elif r == 8:
            lv = v & 15
    return out


def resample(x, up, down):
    """x at up / down of its rate, nothing left above the new rate's half (overlapping pieces)"""
    n = len(x)
    size, edge = down * max(1, 1 << 17 >> down.bit_length()), down * max(1, 1 << 13 >> down.bit_length())
    out = []
    pad = np.concatenate([np.zeros(edge, np.float32), x, np.zeros(edge + size, np.float32)])
    m, e = (size + 2 * edge) * up // down, edge * up // down
    for a in range(0, n, size):
        f = np.fft.rfft(pad[a:a + size + 2 * edge])[:m // 2 + 1]
        if len(f) == m // 2 + 1:
            f[int(m // 2 * 0.95):] *= np.linspace(1, 0, len(f) - int(m // 2 * 0.95))
        out.append((np.fft.irfft(f, m) * (up / down))[e:m - e].astype(np.float32))
    return np.concatenate(out)[:n * up // down] if out else np.zeros(0, np.float32)


# how long a write holds the driver: the chip's busy time and its own waits, in clocks
WRITE_FM, WRITE_SSG = 94, 22


def split(ticks):
    """[(its first clock, [(register, value)])] -> the FM parts' and the square waves' events,
    the noise's periods"""
    fm, sq = [[], [], []], [[], [], []]
    hiss = [(0, 0)]
    for at, regs in ticks:
        for r, v in regs:
            if r < 0x10:
                s = at // 16
                if r < 6:
                    sq[r >> 1].append((s, r & 1, v))
                elif r == 6:
                    hiss.append((s, v))
                elif r == 7:
                    for c in range(3):
                        sq[c].append((s, 7, (v >> c & 1, v >> c + 3 & 1)))
                elif 8 <= r <= 10:
                    sq[r - 8].append((s, 8, v))
                at += WRITE_SSG
            else:
                s = -(-at // 72)
                if r == 0x28 and v & 3 != 3 and not v & 4:
                    fm[v & 3].append((s, 0x28, v))
                elif r >= 0x30 and r & 3 != 3:
                    fm[r & 3].append((s, r & 0xFC, v))
                at += WRITE_FM
    return fm, sq, hiss


def fm_sound(parts, clocks):
    """the FM parts together, 44100 a second, in the chip's units (a part: +/- 8168)"""
    x = np.zeros(clocks // 72, np.float32)
    for e in parts:
        x += fm_part(e, len(x))
    return resample(x, 1323, 1664)


def square_sound(e, hiss, clocks):
    """a square wave, 44100 a second, in the chip's units (+/- 8191)"""
    m = clocks // 16
    noisy = any(r == 7 and not v[1] for _, r, v in e)
    return resample(square_part(e, noise(hiss, m) if noisy else np.zeros(m, np.uint8), m), 147, 832)
