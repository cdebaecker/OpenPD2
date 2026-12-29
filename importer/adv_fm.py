"""The PC-98 game's FM tunes (ADPD_xxF.CMD) read as its FM driver does, and the sound chip.

The driver (EMI.COM, the PC-9801-26K board's YM2203: 3 FM parts, 3 square waves (SSG)) writes
registers at each interrupt of the chip's timer B. A tune (loaded at DS:0x34FE): "CM", the tempo,
6 words (the board with 6 FM parts: never detected, the driver jumps over the test) ... the parts'
starts, counted from the file's byte 0x23. The note tables are read from the player's own EMI.COM;
the instruments, vibratos, envelopes and sound effects from CM_*.DAT. Player gives, tick by tick,
the registers the driver writes.
"""
import os
import struct

CLOCK = 3993600                 # the board's YM2203
# where the driver keeps what (its data segment; its own code segment's tables, from 0x100)
SONG, BASE = 0x34FE, 0x3521
BANKS = {'CM_NEIRO.DAT': 0x4FE, 'CM_SE.DAT': 0x24FE, 'CM_VIV.DAT': 0x28FE, 'CM_LFO.DAT': 0x2CFE, 'CM_ENV.DAT': 0x30FE}
FNUM, PERIOD, CARRIERS = 0x2CA, 0x392, 0x291


def s8(v):
    return v - 256 if v & 0x80 else v


def s16(v):
    v &= 0xFFFF
    return v - 65536 if v & 0x8000 else v


def quot(a, b):
    """idiv: towards 0"""
    return (abs(a) // abs(b)) * (1 if (a < 0) == (b < 0) else -1)


class Part:
    """a part's work area (names: its offsets for an FM part / a square wave's)"""

    def __init__(self, pos):
        self.pos, self.on, self.wait = pos, 1, 0
        self.stack = []
        self.vol = 0                                  # 4 / 4
        self.transpose = self.detune = 0              # 19 1A / 14 15
        self.fixed = 0                                # 1C / 1D: every note's length
        self.tie = self.hold = 0                      # 18 / 13; 28
        self.gate = self.shift = 0                    # 25, 24
        self.sound = 0                                # 10 / 7
        self.freq = self.vib = self.vib0 = 0          # 12 14 16 / 0B 0D 11
        self.slide = self.slid = self.step = 0        # 1E 1F 21 / 17 18 1A
        self.slots = self.carriers = 0                # 23, 5
        self.tl, self.rr = [0] * 4, [0] * 4           # 6, 0A
        self.env = self.env0 = self.level = 0         # 9 0F 8
        self.muted = 0                                # 1C: a sound effect has the wave
        self.last = 0                                 # 1F: the period written last


class Player:
    def __init__(self, data, banks):
        """data: a .CMD; banks: the game's files, CM_*.DAT and EMI.COM"""
        m = self.m = bytearray(0x10000)
        for n, a in BANKS.items():
            m[a:a + len(banks[n])] = banks[n]
        m[SONG:SONG + len(data)] = data
        self.code = bytes(0x100) + banks['EMI.COM']
        self.out = []
        self.t = -1
        self.jumps = {}                               # {part: [(tick, back to)]}: the endless loops
        self.fading, self.count = 0, 0
        self.fm_down = self.ssg_down = self.speed = 0
        self.stopped = False
        self.start()

    def w(self, a):
        return self.m[a & 0xFFFF] | self.m[a + 1 & 0xFFFF] << 8

    def table(self, a, n):
        return struct.unpack_from('<H', self.code, a + 2 * (n & 0xFF))[0]

    def send(self, r, v):
        self.out.append((r & 0xFF, v & 0xFF))

    def tempo(self, v):
        self.tb = v
        for r, x in ((0x25, 0), (0x24, 0), (0x26, v), (0x27, 0), (0x27, 0x30), (0x27, 0x3A)):
            self.send(r, x)

    # --- function 4: the tune's start; 7: its volumes come up in 12 ticks; 6: down
    def start(self):
        self.tb = 0x50                                # (the driver's own, until the tune's)
        self.fx_ticks, self.fx_prio, self.fx_mask, self.fx_pos, self.fx_down = 0, 0, 0, 0, 0
        self.mixer, self.noise = 0xB8, 0
        self.drums, self.drum = 0, 0xFF               # 275, 276
        self.tempo(self.tb)
        self.send(7, self.mixer), self.send(6, 0)
        self.tempo(self.m[SONG + 2])
        self.fm = [Part(self.w(SONG + 3 + 2 * i) + BASE) for i in range(3)]
        self.ssg = [Part(self.w(SONG + 9 + 2 * i) + BASE) for i in range(3)]
        self.send(0x22, 8)
        for r in (0xB4, 0xB5, 0xB6):
            self.send(r, 0xC0)
        self.send(0x29, 0x82)

    def fade_in(self, speed=0):
        self.fading, self.speed, self.count, self.ssg_down, self.fm_down = 2, speed, 0, 12, 0x48

    def fade_out(self, speed=8):
        self.fading, self.speed, self.count, self.ssg_down, self.fm_down = 1, speed, 0, 0, 0

    def stop(self):
        """function 5"""
        if self.stopped:
            return
        self.fading, self.stopped = 0, True
        self.send(0x27, 0x30)
        for c in (6, 5, 4):                           # (the parts the board has not)
            self.send(0x28, c)
        for c in (2, 1, 0):
            for k in range(4):                        # (its high half: whatever DI points at; a note let go ignores it)
                self.send(0x80 + 4 * k + c, 0xF)
            self.send(0x28, c)
        for c in (2, 1, 0):
            self.send(8 + c, 0)

    # --- the FM parts
    def release(self, c, p):
        for k in range(4):
            self.send(0x80 + 4 * k + c, p.rr[k] | 0xF)

    def volume(self, c, p, v):
        for k in range(4):
            t = p.tl[k]
            if p.carriers >> k & 1:
                t += (~v & 0xFF) >> 1
                t = 0x7F if t & 0x80 else t
            self.send(0x40 + 4 * k + c, t)

    def instrument(self, c, p, n):
        m = self.m
        a = self.w(0x4FE + 2 * n) + 0x4FE
        p.slots = (~m[a] & 0xF) << 4
        a += 8
        for k in range(4):
            self.send(0x30 + 4 * k + c, m[a + k] << 4 | m[a + 4 + k])
        p.tl = list(m[a + 8:a + 12])
        a += 12
        for k in range(4):
            self.send(0x50 + 4 * k + c, m[a + k] << 6 | m[a + 4 + k])
        a += 8
        for k in range(4):
            self.send(0x60 + 4 * k + c, m[a + k] | 0x80)
        for k in range(4):
            self.send(0x70 + 4 * k + c, m[a + 4 + k])
        a += 8
        for k in range(4):
            p.rr[k] = (m[a + k] << 4 | m[a + 4 + k]) & 0xFF
            self.send(0x80 + 4 * k + c, p.rr[k])
        a += 8
        for k in range(4):
            self.send(0x90 + 4 * k + c, 0)
        v = (m[a] << 3 | m[a + 1]) & 0xFF
        p.carriers = self.code[CARRIERS + m[a + 1]]
        self.send(0xB0 + c, v)
        self.volume(c, p, p.vol)

    def pitch(self, c, f):
        self.send(0xA4 + c, f >> 8), self.send(0xA0 + c, f)

    def key(self, c, p):
        self.send(0x28, p.slots + c)

    def length(self, p):
        """the event's time: every note's, or the byte that follows"""
        if p.fixed:
            return p.fixed
        p.pos += 1
        return self.m[p.pos - 1]

    def fm_note(self, c, p, n):
        m = self.m
        if c == 2 and self.drums:                     # (drums: each note its instrument, then its pitch)
            self.release(c, p)
            p.vib = p.vib0
            if self.drum != n:
                self.drum = n
                self.instrument(c, p, n)
                self.volume(c, p, p.vol)
            p.freq = self.table(FNUM, m[p.pos])
            p.pos += 1
            self.pitch(c, p.freq)
            for k in range(4):
                self.send(0x80 + 4 * k + c, p.rr[k])
            self.key(c, p)
            p.gate = p.fixed or m[p.pos]
            p.sound = 1
            return
        if not p.tie:
            self.release(c, p)
            p.vib = p.vib0
        p.tie = p.hold = 0
        p.freq = self.table(FNUM, n + p.transpose) + p.detune & 0xFFFF
        self.pitch(c, p.freq)
        self.release(c, p)
        self.key(c, p)
        if p.fixed:
            n, after, gate = p.fixed, m[p.pos], p.freq & 0xFF
        else:
            n, after, gate = m[p.pos], m[p.pos + 1], 0xFF
        if after != 0x84:                             # (else tied: the next note goes on)
            gate = n >> (p.shift & 3)
            if p.shift & 4:
                gate = n - gate
            gate = gate or 1
        p.gate = gate
        p.sound = 1

    def fm_slide(self, c, p):
        """8F: a note that slides to another"""
        m = self.m
        if not p.tie:
            self.release(c, p)
            self.send(0x28, c)
            p.vib = p.vib0
        p.tie = p.hold = 0
        f = p.freq = self.table(FNUM, m[p.pos] + p.transpose) + p.detune & 0xFFFF
        self.pitch(c, f)
        for k in range(4):
            self.send(0x80 + 4 * k + c, p.rr[k])
        self.key(c, p)
        g = self.table(FNUM, m[p.pos + 1] + p.transpose) + p.detune
        p.pos += 2
        p.slide, p.slid = m[p.pos], 0
        p.step = quot(s16(2 * g - 2 * f), p.slide) & 0xFFFF
        p.gate = (p.fixed or m[p.pos]) + 1 & 0xFF
        p.sound = 1

    def flow(self, i, p, op):
        """the commands both kinds share: calls, loops, jumps; False for another"""
        m, a = self.m, p.pos
        if op == 0x85:                                # call
            p.pos = self.w(a) + BASE
            p.stack.append([1, p.pos, a + 2])
        elif op == 0x8B:                              # call n times
            p.pos = self.w(a + 1) + BASE
            p.stack.append([m[a], p.pos, a + 3])
        elif op == 0x86:                              # return
            n, top, back = e = p.stack[-1]
            if n == 1:
                p.pos = back
                p.stack.pop()
            else:
                e[0], p.pos = n and n - 1, top
                self.jump(i, n, top)
        elif op == 0x87:                              # go to
            p.pos = self.w(a) + BASE
            self.jump(i, 0, p.pos)
        elif op == 0x8C:                              # n times
            p.pos += 1
            p.stack.append([m[a], p.pos])
        elif op == 0x8D:
            n, top = e = p.stack[-1]
            if n == 1:
                p.stack.pop()
            else:
                e[0], p.pos = n and n - 1, top
                self.jump(i, n, top)
        else:
            return False
        return True

    def jump(self, i, n, top):
        if n == 0:
            self.jumps.setdefault(i, []).append((self.t, top))

    def fm_part(self, c, p):
        m = self.m
        if p.on:
            if not p.hold and p.gate:
                p.gate -= 1
                if p.gate == 0:
                    self.send(0x28, c)
            while p.wait == 0:
                op = m[p.pos]
                p.pos += 1
                if op < 0x80:
                    self.fm_note(c, p, op)
                    p.wait = self.length(p)
                    break
                if self.flow(c, p, op):
                    continue
                a, b = m[p.pos], m[p.pos + 1]
                if op in (0x81, 0x82):                # a rest: the pitch stands still
                    p.sound = 0
                    p.wait = self.length(p)
                    break
                if op == 0x83:
                    p.vol = a
                    self.volume(c, p, a)
                elif op == 0x84:
                    p.tie = 1
                elif op == 0x89:
                    p.transpose = a
                elif op == 0x8A:
                    p.vib0 = self.w(0x28FE + 2 * s8(a)) + 0x28FE & 0xFFFF
                elif op == 0x8E:
                    self.send(0x28, c)
                    self.release(c, p)
                    p.sound = p.on = 0
                    break
                elif op == 0x8F:
                    self.fm_slide(c, p)
                    p.wait = self.length(p)
                    break
                elif op == 0x90:
                    p.detune = a | b << 8
                elif op == 0x91:
                    p.pos += 1
                    p.wait = self.length(p)
                    break
                elif op == 0x92:
                    self.release(c, p)
                    self.send(0x28, c)
                    self.instrument(c, p, a)
                elif op == 0x93:
                    self.tempo(a)
                elif op == 0x96:                      # the tune's end
                    self.stop()
                    c = 0                             # (the stop leaves 0 in the part's number)
                    p.wait = self.length(p)
                    break
                elif op in (0x97, 0x98):
                    self.drums = op == 0x97
                elif op == 0x9B:
                    p.fixed = a
                elif op == 0x9C:
                    p.fixed = 0
                elif op == 0x9D:
                    self.send(a, b)
                elif op == 0x9E:
                    p.shift = a
                elif op == 0xA0:
                    p.transpose = p.transpose + a & 0xFF
                elif op == 0xA1:
                    p.detune = p.detune + (a | b << 8) & 0xFFFF
                elif op in (0xA2, 0xA3, 0xA4):        # (the other board's: left, right, its LFO)
                    k, bits, up = {0xA2: (0, 3, 6), 0xA3: (1, 7, 0), 0xA4: (2, 3, 4)}[op]
                    pan = p.__dict__.setdefault('pan', [0xC0, 0, 0])
                    pan[k] = (a & bits) << up & 0xFF
                    self.send(0xB4 + c, pan[0] | pan[1] | pan[2])
                elif op == 0xA5:
                    self.send(0x22, a & 0x7F)
                p.pos += {0x83: 1, 0x88: 1, 0x89: 1, 0x8A: 1, 0x90: 2, 0x92: 1, 0x93: 1, 0x94: 1, 0x99: 1, 0x9A: 1, 0x9B: 1,
                          0x9D: 2, 0x9E: 1, 0xA0: 1, 0xA1: 2, 0xA2: 1, 0xA3: 1, 0xA4: 1, 0xA5: 1, 0xA6: 1, 0xA7: 2}.get(op, 0)
        p.wait = p.wait - 1 & 0xFF
        if not (c == 2 and self.drums):
            if not p.sound:
                return
            v = self.w(p.vib)
            if v == 0x7FFF:
                p.vib = p.vib + self.w(p.vib + 2) & 0xFFFF
                v = self.w(p.vib)
            p.vib = p.vib + 2 & 0xFFFF
            f = p.freq - v
            if p.slide:
                p.slide -= 1
                f += p.slid >> 1
                p.slid = p.slid + p.step & 0xFFFF
            self.pitch(c, f & 0xFFFF)
        if self.fading:
            self.volume(c, p, max(p.vol - self.fm_down, 0))

    # --- the square waves
    def wave_start(self, p):
        p.env, p.vib = p.env0, p.vib0
        p.last = 0xFFFF

    def ssg_part(self, c, p):
        m, i = self.m, 3 + c
        while p.on and p.wait == 0:
            op = m[p.pos]
            p.pos += 1
            a, b = m[p.pos], m[p.pos + 1]
            if op < 0x80:
                if not p.tie:
                    self.send(8 + c, 0)
                    self.wave_start(p)
                p.tie = 0
                p.freq = self.table(PERIOD, op + p.transpose) + p.detune & 0xFFFF
                p.level, p.sound = p.vol, 1
            elif op >= 0xC0:                          # a sound effect
                self.effect(op - 0xC0)
            elif self.flow(i, p, op):
                continue
            elif op == 0x81:
                self.send(8 + c, 0)
                p.sound = 0
            elif op == 0x82:
                p.sound = 0
            elif op == 0x8E:
                self.send(8 + c, 0)
                p.sound = p.on = 0
                break
            elif op == 0x8F:                          # a slide
                if not p.tie:
                    self.wave_start(p)
                p.tie = 0
                p.freq = self.table(PERIOD, a + p.transpose) + p.detune & 0xFFFF
                p.level = p.vol
                g = self.table(PERIOD, b + p.transpose) + p.detune
                p.pos += 2
                p.slide, p.slid, p.sound = m[p.pos], 0, 1
                p.step = quot(s16((g << 4) - (p.freq << 4)), p.slide) & 0xFFFF
            elif op == 0x91:
                p.pos += 1
            elif op == 0x96:
                self.stop()
                c = 0
            else:
                if op == 0x83:
                    p.vol = a
                elif op == 0x84:
                    p.tie = 1
                elif op == 0x88:
                    p.env0 = self.w(0x30FE + 2 * s8(a)) + 0x30FE & 0xFFFF
                elif op == 0x89:
                    p.transpose = a
                elif op == 0x8A:
                    p.vib0 = self.w(0x2CFE + 2 * s8(a)) + 0x2CFE & 0xFFFF
                elif op == 0x90:
                    p.detune = a | b << 8
                elif op == 0x93:
                    self.tempo(a)
                elif op == 0x94:
                    self.fx_down = a
                elif op == 0x99:                      # noise: with the tone (0) or alone
                    self.mixer = self.mixer | 1 << c if a == 0 else self.mixer & ~(1 << c)
                    self.mixer &= ~(8 << c) & 0xFF
                    self.noise = b
                    self.send(7, self.mixer), self.send(6, b)
                elif op == 0x9A:
                    self.mixer = self.mixer & ~(1 << c) & 0xFF | 8 << c
                    self.send(7, self.mixer)
                elif op == 0x9B:
                    p.fixed = a
                elif op == 0x9C:
                    p.fixed = 0
                elif op == 0x9D:
                    self.send(a, b)
                elif op == 0xA0:
                    p.transpose = p.transpose + a & 0xFF
                elif op == 0xA1:
                    p.detune = p.detune + (a | b << 8) & 0xFFFF
                p.pos += {0x83: 1, 0x88: 1, 0x89: 1, 0x8A: 1, 0x90: 2, 0x92: 1, 0x93: 1, 0x94: 1, 0x99: 2, 0x9B: 1, 0x9D: 2,
                          0x9E: 1, 0xA0: 1, 0xA1: 2, 0xA2: 1, 0xA3: 1, 0xA4: 1, 0xA5: 1, 0xA6: 1, 0xA7: 2}.get(op, 0)
                continue
            p.wait = self.length(p)
            break
        p.wait = p.wait - 1 & 0xFF
        if not p.sound:
            return
        v = m[p.env]
        if v & 0x80:
            p.env = p.env + s8(v) & 0xFFFF
            v = m[p.env]
        p.env = p.env + 1 & 0xFFFF
        lv = max(p.level - v, 0)
        if self.fading:
            lv = max(lv - self.ssg_down, 0)
        if not p.muted:
            self.send(8 + c, min(lv, 0xF))
        v = self.w(p.vib)
        if v == 0x7FFF:
            p.vib = p.vib + self.w(p.vib + 2) & 0xFFFF
            v = self.w(p.vib)
        p.vib = p.vib + 2 & 0xFFFF
        f = p.freq
        if p.slide:
            p.slide -= 1
            f += p.slid >> 4
            p.slid = p.slid + p.step & 0xFFFF
        f = f - v & 0xFFFF
        if not p.muted and f != p.last:
            p.last = f
            self.send(2 * c + 1, f >> 8), self.send(2 * c, f)

    # --- the sound effects (CM_SE.DAT): square waves taken from the tune, a step a tick
    def effect(self, n):
        a = self.w(0x24FE + 2 * n) + 0x24FE & 0xFFFF
        if self.fx_prio > self.m[a]:
            return
        if self.fx_ticks:
            self.effect_end()
        self.fx_mask = self.m[a + 1]
        self.send(7, self.m[a + 2])
        self.fx_ticks, self.fx_prio, self.fx_pos = self.w(a + 3), self.m[a], a + 5
        for c in range(3):
            if self.fx_mask >> c & 1:
                self.ssg[c].muted = 1

    def effect_end(self):
        for c in range(3):
            if self.fx_mask >> c & 1:
                self.send(8 + c, 0)
                self.ssg[c].muted = 0
        self.send(7, self.mixer), self.send(6, self.noise)
        self.fx_prio = 0

    def effect_tick(self):
        if not self.fx_ticks:
            return
        self.fx_ticks -= 1
        if not self.fx_ticks:
            self.effect_end()
            return
        self.send(6, self.w(self.fx_pos))
        self.fx_pos += 2
        for c in range(3):
            if self.fx_mask >> c & 1:
                f, v = self.w(self.fx_pos), self.m[self.fx_pos + 2]
                self.send(2 * c + 1, f >> 8), self.send(2 * c, f)
                v = max(v - self.fx_down, 0)
                if self.fading:
                    v = max(v - self.ssg_down, 0)
                self.send(8 + c, v)
                self.fx_pos += 4

    # --- its interrupt, a tick
    def tick(self):
        for c, p in enumerate(self.fm):
            self.fm_part(c, p)
        for c, p in enumerate(self.ssg):
            self.ssg_part(c, p)
        self.effect_tick()
        if self.fading:
            if self.count:
                self.count -= 1
            else:
                self.count = self.speed
                if self.fading == 1:
                    self.fm_down, self.ssg_down = self.fm_down + 6 & 0xFF, self.ssg_down + 1
                    if self.ssg_down == 12:
                        self.stop()
                        return
                else:
                    self.fm_down, self.ssg_down = self.fm_down - 6 & 0xFF, self.ssg_down - 1
                    if self.ssg_down < 0:
                        self.fading = 0
        self.send(0x27, 0x3A)

    def run(self, ticks, calls=()):
        """([(tick, [(register, value)])], the first at -1 (the start); [(tick, timer B)]; the tick
        it ended, or None), the volumes coming up as when the game starts a tune. calls:
        {tick: ('effect', n) or ('fade_out',)}, made before it"""
        self.fade_in()
        ev, tm, end = [(-1, self.out)], [], None
        for t in range(ticks):
            self.out, self.t = [], t
            if t in calls:
                getattr(self, calls[t][0])(*calls[t][1:])
            if not tm or tm[-1][1] != self.tb:
                tm.append((t, self.tb))
            self.tick()
            ev.append((t, self.out))
            if self.stopped:
                end = t
                break
        return ev, tm, end


# --- the import: the tunes and effects as sound files
SQUARE = 2 / 3                  # a square wave's level beside a FM part's (fmgen's; the board's own not known)
GAIN = 0.7                      # the chip's units -> 16 bits: about as loud as the MIDI tunes, never cut
BATTLES = (5, 6, 7, 8)          # the battles' tunes: their square waves apart, for the sound effects to take
HISS = 16                       # the noise's period under an effect (they step through 4-30, most at 8-24)
SETTLE = 400                    # ticks past the first repeated one, for the notes still sounding


def clocks(ev, tm):
    """the ticks' registers with the clock each begins at; {tick: its clock}; the whole's length"""
    tb, at, out, starts = dict(tm), 0, [], {}
    cur = tm[0][1]
    for t, e in ev:
        out.append((at, e))
        if t >= 0:
            cur = tb.get(t, cur)
            starts[t] = at
            at += (256 - cur) * 1152
    return out, starts, at


def tune_ticks(data, banks):
    """(the loop's first tick, its length): from the first on, each tick's registers are those
    written a loop later, and so are all the chip holds (50F's bass has another sound the first
    time through)"""
    p = Player(data, banks)
    n = 4000
    while not all(len(p.jumps.get(i, ())) > 1 for i in range(6)) or n < p.jumps[0][1][0] + SETTLE:
        n *= 2
        p = Player(data, banks)
        ev, tm, _ = p.run(n)
    size = p.jumps[0][1][0] - p.jumps[0][0][0]
    assert all(j[1][0] - j[0][0] == size for j in p.jumps.values())
    a = n - size - 1
    while a >= 0 and ev[a + 1][1] == ev[a + size + 1][1]:
        a -= 1
    regs, held = {}, []                               # (what the chip holds before each tick)
    for _, e in ev:
        for r, v in e:
            if 0x30 <= r < 0xA0 or r >= 0xB0 or r < 0x10 or r in (0x26, 0x28):
                regs[(r, v & 3) if r == 0x28 else r] = v
        held.append(dict(regs))
    return next(i for i in range(a + 1, n - size) if held[i] == held[i + size]), size


def _pcm(root, name, x, loop=None):
    import numpy
    import pd2_import
    x = x * GAIN
    if loop is not None:                              # no click: the last 30 ms melt into the loop start's
        k, q = 1323, numpy.arange(1, 1324) / 1323
        x[-k:] = x[-k:] * (1 - q) + x[loop - k:loop] * q
    x = numpy.clip(numpy.rint(x), -32768, 32767).astype('<i2')
    return pd2_import._write_pcm(os.path.join(root, name), x.tobytes(), 44100, 1)


def _export_tune(job):
    """(its number, its entry of music.json): the FM parts and the square waves in one file, or
    for a battle's tune one each; hiss: the waves' files with the effects' noise over them"""
    k, name, data, banks, root = job
    import ym2203
    first, size = tune_ticks(data, banks)
    first += SETTLE
    ev, tm, _ = Player(data, banks).run(first + size)
    ticks, starts, whole = clocks(ev, tm)
    fm, sq, hiss = ym2203.split(ticks)
    loop = round(starts[first] * 44100 / CLOCK)
    base = name[:-4].lower()
    x = ym2203.fm_sound(fm, whole)
    waves = [ym2203.square_sound(e, hiss, whole) * SQUARE for e in sq]
    e = {'seconds': len(x) / 44100, 'loop': loop / 44100, 'tick': (256 - tm[0][1]) * 1152 / CLOCK}
    if k not in BATTLES:
        e['files'] = [_pcm(root, base, x, loop)]
        e['files'] += [_pcm(root, base + '_sq', sum(waves), loop)]
    else:
        e['files'] = [_pcm(root, base, x, loop)]
        e['files'] += [_pcm(root, '%s_sq%d' % (base, c + 1), waves[c], loop) for c in range(3)]
        e['hiss'] = []
        for c in range(2):                            # (every effect takes the third)
            noisy = [(s, r, (v[0], 0) if r == 7 else v) for s, r, v in sq[c]]
            e['hiss'].append(_pcm(root, '%s_hiss%d' % (base, c + 1),
                                  ym2203.square_sound(noisy, [(0, HISS)], whole) * SQUARE, loop))
    return str(k), tm[0][1], e


def _export_effect(job):
    tb, n, data, banks, root = job
    import ym2203
    p = Player(data, banks)
    p.out = []
    p.effect(n)
    prio, mask, count = p.fx_prio, p.fx_mask, p.fx_ticks
    ev = [(-1, p.out)]
    for t in range(count):
        p.out = []
        p.effect_tick()
        ev.append((t, p.out))
    ticks, _, whole = clocks(ev[:-1], [(0, tb)])      # (its last tick gives the waves back)
    _, sq, hiss = ym2203.split(ticks)
    x = sum(ym2203.square_sound(sq[c], hiss, whole) for c in range(3) if mask >> c & 1) * SQUARE
    return tb, n, {'file': _pcm(root, 'fm_se%d_%02x' % (n, tb), x), 'seconds': len(x) / 44100, 'prio': prio, 'mask': mask}


def export(banks, root):
    """the FM tunes and the effects as files in root; music.json's 'fm': {n: {files, seconds,
    loop, tick: seconds, se: [{file, seconds, prio, mask}], hiss}}"""
    if 'EMI.COM' not in banks or 'FM.CFG' not in banks:
        print('  FM music: not rendered (no EMI.COM)')
        return {}
    try:
        import ym2203  # noqa: F401
    except ImportError:
        print('  FM music: not rendered (no numpy)')
        return {}
    from concurrent.futures import ProcessPoolExecutor
    names = [x.strip() for x in banks['FM.CFG'].decode('ascii').splitlines()][1:12]
    mine = {n: banks[n] for n in [*BANKS, 'EMI.COM']}
    jobs = [(k + 1, n, banks[n], mine, root) for k, n in enumerate(names)]
    with ProcessPoolExecutor(min(6, os.cpu_count() or 1)) as ex:
        done = list(ex.map(_export_tune, jobs))
        fx = {}
        for tb, n, e in ex.map(_export_effect, [(tb, n, jobs[0][2], mine, root) for tb in sorted({d[1] for d in done}) for n in range(5)]):
            fx.setdefault(tb, []).append(e)
    for k, tb, e in done:
        e['se'] = fx[tb]
    print('  FM music: %d tunes rendered' % len(done))
    return {k: e for k, _, e in done}
