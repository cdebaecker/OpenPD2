"""The PC-98 game's tunes (ADPD_xxM.MID: not Standard MIDI Files) read as its MIDI driver does.

The driver (NARU.COM, an MPU board and a Roland GS module) plays 16 tracks of 4-byte events.
The file: 16 bytes, each track's MIDI channel (FF: unused); +10 the tempo; +11 the volume; +12 the
transposition; +13 16 words, the tracks' starts (from +33). An event is [note, wait, length,
velocity] below 80, else a command [code, wait, a, b]. Player gives, tick by tick, the bytes the
driver sends; smf() writes them as a Standard MIDI File, with the loop's bounds.
"""
import hashlib
import struct

CLOCK = 2457600                 # the PC-98 timer's (5 MHz machines; the others' tunes differ by < 0.1 %)
DIVISION = 48                   # ticks a quarter note: tempo 128 is 101.2 ticks a second


class Player:
    def __init__(self, data, banks=None):
        """banks: {'CHORUS.DAT', 'REVERB.DAT', 'RHYTHM.DAT'} (GS settings some tunes send)"""
        self.d, self.banks, self.out = data, banks or {}, []
        self.pos = [0x33 + struct.unpack_from('<H', data, 0x13 + 2 * i)[0] for i in range(16)]
        self.start = list(self.pos)
        self.transpose, self.volume = data[0x12], data[0x11]
        self.reset()

    def reset(self):
        self.chan = list(self.d[:16])
        self.pos = list(self.start)
        self.wait, self.vel = [0] * 16, [0] * 16
        self.loops = [[] for _ in range(16)]
        self.addr, self.dev = [0] * 16, [0x1042] * 16
        self.notes = []                               # [channel, note, ticks left]
        self.base = self.tempo = self.d[0x10]
        self.jumps = {}                               # the endless loops taken: {track: [(tick, back to)]}
        self.on = True
        self.level, self.fading, self.hold = 0x80, False, 0
        self.fx, self.fx_wait = None, 0

    def effect(self, n):
        """function 0Eh: SE_MIDI.DAT's sound n on channel 16, over the tune, at its tempo"""
        d = self.banks['SE_MIDI.DAT']
        self.fx, self.fx_wait = struct.unpack_from('<H', d, 2 * n)[0], 0
        for e in [e for e in self.notes if e[0] == 15]:
            self.send(0x9F, e[1], 0)
            self.notes.remove(e)

    def fade(self, speed=2):
        """functions 9 and 3: the volume down to 0, where the tune stops"""
        self.speed, self.level, self.hold, self.fading = speed, 0x80, 0, True
        self.master(self.level)

    # --- what it sends
    def send(self, *b):
        self.out += [x & 0xFF for x in b]

    def gs(self, *b):
        """a Roland DT1: its checksum is the driver's (from the address on)"""
        self.send(0xF0, 0x41, 0x10, 0x42, 0x12, *b)
        self.send(-sum(b) & 0x7F, 0xF7)

    def gs_reset(self):
        self.send(0xF0, 0x41, 0x10, 0x42, 0x12, 0x40, 0, 0x7F, 0, 0x41, 0xF7)

    def quiet(self):
        for c in range(16):
            self.send(0xB0 | c, 0x79, 0, 0xB0 | c, 0x7B, 0, 0xB0 | c, 0x78, 0)

    def master(self, level):
        v = min((self.volume * level * 2 & 0xFFFF) >> 8, 0x7F)
        self.send(0xF0, 0x7F, 0x7F, 4, 1, 0x7F, v, 0xF7)
        self.gs(0x40, 0, 4, v)

    def bank(self, name, n):
        d = self.banks.get(name)
        return d[struct.unpack_from('<H', d, 2 * n)[0]:] if d else b''

    # --- its interrupt, a tick
    def divisor(self):
        x = ((0x2EE0 * 0x103) >> 2) // (2 * max(self.tempo, 0x19))
        return x << 2 & 0xFFFF

    def _fade(self):
        self.hold -= 1
        if not self.fading or self.hold >= 0:
            return
        self.hold = (1, 1, 1, 3, 5, 7, 9, 11)[self.speed]
        self.level -= (6, 4, 2, 2, 2, 2, 2, 2)[self.speed]
        if self.level <= 0:
            self.level, self.on, self.fading, self.fx = 0, False, False, None
            self.quiet()
        self.master(self.level)

    def _effect(self):
        """an event a tick, once its wait is over"""
        if self.fx is None:
            return
        self.fx_wait -= self.fx_wait > 0
        if self.fx_wait:
            return
        op, a, b, c = ev = self.banks['SE_MIDI.DAT'][self.fx:self.fx + 4]
        self.fx += 4
        if op < 0x80:
            self.fx_wait = a
            self.note(None, ev)
        elif op == 0xFE:
            self.fx = None
        else:
            self.fx_wait = a
            self.send(*{0xEB: (0xBF, b, c), 0xEC: (0xCF, b), 0xEE: (0xEF, b, c)}[op])

    def note(self, i, ev):
        n, _, length, vel = ev
        n = n + self.transpose & 0xFF
        if length == 0 or vel == 0 or len(self.notes) >= 0x3F or n == 0:
            return
        c = 15 if i is None else self.chan[i]
        for e in self.notes:
            if e[0] == c and e[1] == n:               # (held over: no new attack)
                e[2] = length
                return
        self.notes.append([c, n, length])
        self.send(0x90 | c & 15, n, vel + (0 if i is None else self.vel[i]))

    def command(self, i, ev):
        op, a, b, c = ev
        ch = self.chan[i]
        if op < 0xF8 or op == 0xFF:
            self.wait[i] += a
        if op == 0xDD:
            self.addr[i] = b | c << 8
        elif op == 0xDE:
            x = self.addr[i]
            dv = self.dev[i]
            self.send(0xF0, 0x41, dv, dv >> 8, 0x12, x, x >> 8, b, c, -(x + (x >> 8) + b + c) & 0x7F, 0xF7)
        elif op == 0xDF:
            self.dev[i] = b | c << 8
        elif op == 0xE2:
            self.send(0xB0 | ch, 0, c, 0xC0 | ch, b)
        elif op == 0xE7:
            self.tempo = min(max(b * self.base >> 6, 1), 0xFF)
        elif op == 0xEA:
            self.send(0xD0 | ch, b)
        elif op == 0xEB:
            self.send(0xB0 | ch, b, c)
        elif op == 0xEC:
            self.send(0xC0 | ch, b)
        elif op == 0xED:
            self.send(0xA0 | ch, b)
        elif op == 0xEE:
            self.send(0xE0 | ch, b, c)
        elif op == 0xF0:
            self.vel[i] = self.vel[i] + b & 0xFF
        elif op == 0xF9:
            if len(self.loops[i]) < 10:
                self.loops[i].append([self.pos[i], 0])
        elif op == 0xF8 and self.loops[i]:
            top = self.loops[i][-1]
            if a:
                top[1] += 1
            if a and top[1] >= a:
                self.loops[i].pop()
            else:
                if not a:
                    self.jumps.setdefault(i, []).append((self.t, top[0]))
                self.pos[i] = top[0]
        elif op == 0xFA:
            self.base = self.tempo = a
        elif op == 0xFB:                              # the drums' levels: 41 m nn, no m = 3
            d = self.bank('RHYTHM.DAT', a)
            k = 0
            while k < len(d) and d[k] != 0xFF:
                nn, k = d[k], k + 1
                for m in (1, 2, 4, 5, 6):
                    self.gs(0x41, m, nn, d[k])
                    k += 1
        elif op in (0xFC, 0xFD):
            name, first, cnt = ('CHORUS.DAT', 0x38, 8) if op == 0xFC else ('REVERB.DAT', 0x30, 7)
            for k, v in enumerate(self.bank(name, a)[:cnt]):
                self.gs(0x40, 1, first + k, v)
        elif op == 0xFE:
            self.chan[i] = 0xFF
            self.on = any(x != 0xFF for x in self.chan)

    def tick(self):
        for i in range(16):
            if self.chan[i] != 0xFF and self.wait[i]:
                self.wait[i] -= 1
        keep = []
        for e in self.notes:
            e[2] = e[2] - 1 & 0xFF
            if e[2]:
                keep.append(e)
            else:
                self.send(0x90 | e[0] & 15, e[1], 0)
        self.notes = keep
        for i in range(16):
            while self.on and self.chan[i] != 0xFF and self.wait[i] == 0:
                p = self.pos[i]
                ev = self.d[p:p + 4]
                self.pos[i] = p + 4
                if ev[0] < 0x80:
                    self.wait[i] = ev[1]
                    self.note(i, ev)
                else:
                    self.command(i, ev)
            if not self.on:
                return
        self._fade()
        self._effect()

    def run(self, ticks, calls=()):
        """([(tick, bytes)], the first at -1 (the load and the start); [(tick, the timer's count)];
        the tick it ended, or None). calls: {tick: ('effect', n) or ('fade',)}, made before it"""
        self.reset()
        self.out, self.t = [], -1
        self.gs_reset(), self.quiet(), self.master(0)            # function 0
        self.quiet(), self.master(0x80)                          # function 1
        ev, tm, end = [(-1, bytes(self.out))], [], None
        for t in range(ticks):
            self.out, self.t = [], t
            if t in calls:
                getattr(self, calls[t][0])(*calls[t][1:])
            cnt = self.divisor()
            self.tick()
            if not self.on and self.level == 0:                  # (faded out)
                end = t
            elif not self.on:                                    # 0x703: the end
                self.quiet(), self.master(0), self.gs_reset()
                end = t
            if self.out:
                ev.append((t, bytes(self.out)))
            if not tm or tm[-1][1] != cnt:
                tm.append((t, cnt))
            if end is not None:
                break
        return ev, tm, end


# --- as a Standard MIDI File, and rendered -----------------------------------------------------

LONG = 600.0                    # seconds rendered when a tune's parts do not loop together


def _messages(b):
    """the MIDI messages of a run of bytes (the driver sends every status byte)"""
    i = 0
    while i < len(b):
        n = b.index(0xF7, i) + 1 - i if b[i] == 0xF0 else 2 if b[i] & 0xF0 in (0xC0, 0xD0) else 3
        yield b[i:i + n]
        i += n


def _var(n):
    out = [n & 0x7F]
    while n > 0x7F:
        n >>= 7
        out.append(n & 0x7F | 0x80)
    return bytes(reversed(out))


def smf(data, banks=None):
    """(a format 0 Standard MIDI File, the seconds the loop starts at, its end): it holds the
    tune's start and one pass of its loop, which starts at the second pass (so that the first's
    last notes sound over it). The parts' loops of ADPD_90M are not of one length and drift
    apart: it is written LONG seconds long, looped from its second pass."""
    p = Player(data, banks)
    # until every endless part has looped three times
    ticks = 1 << 14
    while True:
        ev, tm, end = p.run(ticks)
        parts = [i for i in range(16) if p.chan[i] != 0xFF]          # (some end, the others go on)
        if end is not None or all(len(p.jumps.get(i, ())) >= 3 for i in parts):
            break
        ticks *= 2
        if ticks > 1 << 20:
            raise ValueError('a part that neither ends nor loops')
    cnt, k = [], 0
    for t in range(ticks + 1):
        while k + 1 < len(tm) and tm[k + 1][0] <= t:
            k += 1
        cnt.append(tm[k][1])
    us = [round(DIVISION * (cnt[t] + cnt[t + 1]) * 1e6 / CLOCK) for t in range(ticks)]    # a quarter's, from tick t
    at = [0.0]
    for u in us:
        at.append(at[-1] + u / DIVISION / 1e6)
    if end is not None:
        first, last = None, end
    else:
        first = max(p.jumps[i][0][0] for i in parts)
        lens = {p.jumps[i][k + 1][0] - p.jumps[i][k][0] for i in parts for k in range(2)}
        last = first + max(lens)
        if len(lens) > 1:
            while at[last] < LONG:
                last += max(lens)
                if last + 1 >= ticks:
                    ticks *= 2
                    ev, tm, _ = p.run(ticks)
                    us += [us[-1]] * (ticks - len(us))
                    at += [at[-1] + us[-1] / DIVISION / 1e6 * (n + 1) for n in range(ticks + 1 - len(at))]
        else:
            n = last - first
            one = [(t - first, b) for t, b in ev if first < t <= last]
            two = [(t - last, b) for t, b in ev if last < t <= last + n]
            if last + n < ticks and one != two:
                raise ValueError('the loop does not repeat')
    trk, prev, now = bytearray(), 0, None
    evs = dict(ev)
    evs[0] = evs.pop(-1) + evs.get(0, b'')
    for t in range(last + 1):
        ms = [b'\xff\x51\x03' + us[t].to_bytes(3, 'big')] if us[t] != now else []
        now = us[t]
        if t in evs and (t < last or end is not None):
            ms += [b'\xf0' + _var(len(m) - 1) + m[1:] if m[0] == 0xF0 else m for m in _messages(evs[t])]
        for m in ms:
            trk += _var(t - prev) + m
            prev = t
    trk += _var(last - prev) + b'\xff\x2f\0'
    return (b'MThd' + struct.pack('>IHHH', 6, 0, 1, DIVISION) + b'MTrk' + struct.pack('>I', len(trk)) + bytes(trk),
            at[first] if first is not None else None, at[last])


def effect_smf(n, banks, count):
    """(the sound effect n at the timer's count, with 2 s to die away, its seconds)"""
    p = Player(bytes([0xFF] * 16) + bytes([120, 0x7F, 0]) + bytes(32) + b'\xfe\0\0\0', banks)
    p.effect(n)
    trk, prev, t = bytearray(b'\0\xff\x51\x03' + round(DIVISION * 2 * count * 1e6 / CLOCK).to_bytes(3, 'big')), 0, 0
    while p.fx is not None or p.notes:
        p.out = []
        p.tick()
        for m in _messages(bytes(p.out)):
            trk += _var(t - prev) + m
            prev = t
        t += 1
    tail = int(2 * CLOCK / (2 * count))
    trk += _var(t + tail - prev) + b'\xff\x2f\0'
    return (b'MThd' + struct.pack('>IHHH', 6, 0, 1, DIVISION) + b'MTrk' + struct.pack('>I', len(trk)) + bytes(trk),
            (t + tail) * 2 * count / CLOCK)


def tempo_count(data, banks=None):
    """the timer's count the tune keeps longest"""
    _, tm, end = Player(data, banks).run(1 << 14)
    ends = [t for t, _ in tm[1:]] + [end if end is not None else 1 << 14]
    held = {}
    for (t, c), e in zip(tm, ends):
        held[c] = held.get(c, 0) + e - t
    return max(held, key=held.get)


def cd_tracks(cfg):
    """{tune: CD track} of CDDA.CFG: the programs play its line's number + 1 (51C:5C5) of the
    PC-98 POWER DoLLS 2 CD (STARTUP.EXE looks for its \\KOGADO\\PD2), a data track first"""
    lines = [int(x) for x in cfg.split(b'\x1a')[0].split()]
    return {str(n): lines[n] + 1 for n in range(1, len(lines))}


WIN_TUNES, WIN_LOOPS = 0x51EA1C, 0x51E94C      # pd2_3.exe: tune n's file name, its loop's start (+ 4n)


def export_windows(source, root):
    """adv/audio/win_NN.ogg: the 11 tunes of Advanced's Windows edition (BGM\\SoundNNN.wav), from its
    CD image or a folder with pd2_3.exe and BGM. {tune: {file, seconds, loop, waves}}: the program
    (0x40AC00) plays tune n's file and DSPlayer.dll goes back to a byte of its sound at the end"""
    import io
    import os
    import wave
    from concurrent.futures import ThreadPoolExecutor
    import pd2_import
    if os.path.isdir(source):
        there = {}
        for d, _, names in os.walk(source):
            for n in names:
                there.setdefault(n.upper(), os.path.join(d, n))

        def read(name):
            with open(there[name], 'rb') as f:
                return f.read()
    else:
        iso = pd2_import.data_track(pd2_import.find_image(source))
        there = {p.split('/')[-1]: v for p, v in pd2_import.iso_files(iso).items()}

        def read(name):
            return iso[there[name][0]:sum(there[name])]
    if 'PD2_3.EXE' not in there:
        raise SystemExit("no pd2_3.exe in %s: not Advanced's Windows edition" % source)
    exe = read('PD2_3.EXE')
    if hashlib.sha256(exe).hexdigest() not in pd2_import.KNOWN['adv_windows']:
        raise SystemExit('unknown pd2_3.exe: only the version in versions.json is supported')
    os.makedirs(root, exist_ok=True)

    def u32(va):
        return struct.unpack('<I', pd2_import.exe_va(exe, va, 4))[0]

    def tune(n):
        loop = u32(WIN_LOOPS + 4 * n)
        with wave.open(io.BytesIO(read(pd2_import._exe_str(exe, u32(WIN_TUNES + 4 * n)).upper()))) as w:
            ch, rate, frame = w.getnchannels(), w.getframerate(), w.getnchannels() * w.getsampwidth()
            pcm = w.readframes(w.getnframes())
        return str(n), {'file': pd2_import._write_pcm(os.path.join(root, 'win_%02d' % n), pcm, rate, ch),
                        'seconds': len(pcm) / frame / rate, 'loop': loop / frame / rate, 'waves': True}
    with ThreadPoolExecutor(4) as ex:
        tunes = dict(ex.map(tune, range(1, 12)))
    print("  music: %d tunes of the Windows edition" % len(tunes))
    return tunes


FADE = 127                      # ticks: speed 2, 80h to 0 by 2 every other tick


def export(banks, out, fluidsynth, soundfont, windows=None):
    """adv/audio: the tunes and the sound effects rendered (<name>.ogg), and music.json:
    tunes {n: {file, seconds, loop: where it goes back to, fade: seconds, se: [a file each]}}
    (the MIDI ones), fm (adv_fm.export's), cd {n: the CD's track}, win (export_windows', kept
    from an earlier import when windows is not given)"""
    import json
    import os
    import adv_fm
    import pd2_import
    root = os.path.join(out, 'adv', 'audio')
    os.makedirs(root, exist_ok=True)
    win, meta = {}, os.path.join(root, 'music.json')
    if windows:
        win = export_windows(windows, root)
    elif os.path.exists(meta):
        with open(meta, encoding='utf-8') as f:
            win = json.load(f).get('win', {})
    out = {'soundfont': '', 'tunes': {}, 'fm': adv_fm.export(banks, root), 'cd': cd_tracks(banks['CDDA.CFG']), 'win': win}
    fs, sf = pd2_import.find_fluidsynth(fluidsynth), soundfont or pd2_import.default_soundfont()
    if fs and sf:
        out['soundfont'], out['tunes'] = os.path.basename(sf), _export_midi(banks, root, fs, sf)
    else:
        print('  music: MIDI not rendered (no %s)' % ('FluidSynth' if not fs else 'SoundFont'))
    with open(meta, 'w', encoding='utf-8') as f:
        json.dump(out, f, indent=1)


def _export_midi(banks, root, fs, sf):
    import os
    import subprocess
    import tempfile
    import wave
    from array import array
    from concurrent.futures import ThreadPoolExecutor
    import pd2_import
    names = [x.strip() for x in banks['MIDI.CFG'].decode('ascii').splitlines()][1:12]
    n_se = struct.unpack_from('<H', banks['SE_MIDI.DAT'])[0] // 2
    with tempfile.TemporaryDirectory() as tmp:
        def render(name, mid, secs, gain=1.0, loop=None):
            p, wav = os.path.join(tmp, name + '.mid'), os.path.join(tmp, name + '.wav')
            with open(p, 'wb') as f:
                f.write(mid)
            subprocess.run([fs, '-ni', '-q', '-r', '44100', '-T', 'wav', '-O', 's16', '-F', wav, sf, p],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            with wave.open(wav) as w:
                pcm = w.readframes(w.getnframes())
            want = int(round(secs * 44100)) * 4
            pcm = pcm[:want] + bytes(max(0, want - len(pcm)))
            if gain != 1.0:
                pcm = array('h', (int(x * gain) for x in array('h', pcm))).tobytes()
            if loop is not None:                    # no click: the last 30 ms melt into the loop start's
                a, k, at = array('h', pcm), 1323, int(round(loop * 44100))
                for x in range(2 * k):
                    q, e = (x // 2 + 1) / k, len(a) - 2 * k + x
                    a[e] = int(a[e] * (1 - q) + a[2 * (at - k) + x] * q)
                pcm = a.tobytes()
            return pd2_import._write_pcm(os.path.join(root, name), pcm, 44100, 2)

        def tune(k):
            data = banks[names[k]]
            base = names[k][:-4].lower()
            mid, loop, secs = smf(data, banks)
            count = tempo_count(data, banks)
            # (the synthesizer does not take the volume messages: applied here, its square law)
            e = {'file': render(base, mid, secs, (min(data[0x11], 0x7F) / 127) ** 2, loop), 'seconds': secs, 'loop': loop,
                 'fade': FADE * 2 * count / CLOCK, 'se': []}
            for n in range(n_se):
                m, s = effect_smf(n, banks, count)
                e['se'].append(render('%s_se%d' % (base, n), m, s))
            return str(k + 1), e
        with ThreadPoolExecutor(min(6, os.cpu_count() or 1)) as ex:
            tunes = dict(ex.map(tune, range(len(names))))
    print('  music: %d tunes rendered with %s' % (len(tunes), os.path.basename(sf)))
    return tunes
