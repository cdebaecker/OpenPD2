"""Import Advanced POWER DoLLS 2 (PC-98) from your own copy into the engine's data folder.

    python -X utf8 adv_import.py SOURCE [--out DIR] [--fluidsynth EXE] [--soundfont FILE]
                                     [--windows CD]

SOURCE is a folder holding any of:
  - the nine floppy images (.fdd / .vfd, VFD1.00), zipped or not;
  - their files, extracted (all in one folder, or in d1 .. d9 subfolders);
  - an installed game (the \\KOGADO\\PD2_3 folder).

DIR defaults to Godot's user folder for the engine (user://import), as pd2_import.py. The
three parts are told apart by their programs TACTICS1-3.EXE (SHA-256 in versions.json).
Written, next to the Plus Dash import:
  adv/manifest.json              the versions found, the programs' hashes, missions per part
  adv/shell.json                 PD2SHELL's campaign list, kinds, questions and extras' texts
  adv/kabe1.bmp                  the wall behind the extras' scenario lists
  adv/save.json                  the new game's sources: SAVEDATA.ORG decoded (the data segment
                                 from DS:0x11C, 0x47B8 B, as BRIEFn / MAKEINIT load it, its CRC
                                 checked) and MAKEINIT.EXE's initialized data segment
  tables/adv<n>.json             part n's records: machines (32 x 31 B, as TACTICSn has them),
                                 launchers and ammunition in the engine's layout (17 / 12 B:
                                 the PC-98 fields moved where Pd2World reads them) and as the
                                 PC-98 programs keep them (launchers_pc98 17 B, ammo_pc98
                                 11 B: BRIEFn's armament screen reads those); TACTICSn's name
                                 table (DS:0x586E, all its strings), the crew names, the
                                 crew table, MAP_CHG.PCK's entries; TACTICSn's initialized
                                 data segment (data_image [0, bytes]: the scripts' tables)
  adv1/missions/m07.json, maps/m07.png, t07.png: mission 7's second map only
  adv<n>/missions/mNN.json       the 548 B record (and its parsed fields), raw INIT, NPC,
                                 the 27-crew roster (SAVEDATA.TMP), S / M / H layers, texts
  adv<n>/maps/mNN.png            the tactical map (HEX_G.GCP's palette)
  adv<n>/maps/tNN.png            its 256 tiles, 16 a row (the hexes the scripts change)
  adv<n>/messages.json           mes / wmes (MESn / WMESn.PCK entries), rmes (RMESn.SLD),
                                 mes0 (MES0.SLD), each a list of Shift-JIS strings decoded
  adv/audio/                     the 11 tunes and the sound effects rendered with FluidSynth
                                 (adv_music.py; --fluidsynth, or on PATH; --soundfont, default
                                 Windows' gm.dls), music.json: each tune's file, length, loop
                                 start, fade out and effects. Without FluidSynth: no MIDI.
                                 The FM version too (adv_fm.py, ym2203.py; numpy, EMI.COM);
                                 the CD version's track numbers (CDDA.CFG: Plus Dash's import
                                 holds the tracks); with --windows, the recorded tunes of
                                 Advanced's Windows edition (its CD image, or its files)
Nothing from the game is in this repository: everything comes from SOURCE.
The format readers are in formats/.
"""
import argparse
import base64
import hashlib
import io
import json
import os
import struct
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'formats'))
import adv_music  # noqa: E402
import gcp       # noqa: E402
import missions  # noqa: E402
import pd2dt     # noqa: E402
import vfd       # noqa: E402

KNOWN = json.load(open(os.path.join(HERE, 'versions.json'), encoding='utf-8')).get('adv', {})
PARTS = missions.PARTS                       # part: missions
# TACTICS3's data segment is TACTICS1's and TACTICS2's less 0x80 from DS:0x10A on (the
# records, the name and crew tables all lie past it)
SHIFT = {1: 0, 2: 0, 3: 0x80}
MACH, LAUN, AMMO, NAMES = 0x4976, 0x4D56, 0x53B6, 0x586E
CREW_NAMES = (0x57D6, 0x5822)                # given / family name pointers, 38 each
CREW_TABLE = 0x2BA                           # the crew table (64 x 16 B), TACTICS1 DS


def b64(data):
    return base64.b64encode(bytes(data)).decode('ascii')


def pc98_launcher(rec):
    """A PC-98 launcher record (17 B) in the engine's layout (RULES.md 6): AP load +7
    bits 0-4 as they are; the AP cost (word +7 bits 5-9) to +8 bits 0-4; the kind (+8 bits
    2-4) to +8 bits 5-7; the blast radius (+8 bits 5-7) to +9 bits 0-2; the
    magazine flag (+9 bit 0) to +9 bit 3. The rest as they are."""
    r = bytearray(rec)
    ap = ((rec[7] | rec[8] << 8) >> 5) & 0x1F
    r[8] = ap | ((rec[8] >> 2) & 7) << 5
    r[9] = (rec[9] & 0xF0) | (rec[9] & 1) << 3 | ((rec[8] >> 5) & 7)
    return bytes(r)


def pc98_ammo(rec):
    """A PC-98 round (11 B) in the engine's 12-byte layout: +0..+6 as they are; the
    warhead (+7 bits 2-5) also at +8 low 4 bits; the reload AP (word +6 bits 5-9) at +7
    bits 0-4."""
    r = bytearray(rec[:8]) + bytearray(4)
    r[8] = (rec[7] >> 2) & 15
    r[7] = ((rec[6] | rec[7] << 8) >> 5) & 0x1F
    return bytes(r)


# --- the source -------------------------------------------------------------------------

def _disk_files(data):
    """The files of one VFD1.00 floppy image (FAT12)."""
    keys, secs = vfd.vfd_to_raw(data)
    img = vfd.raw_image(keys, secs)
    with tempfile.TemporaryDirectory() as t:
        out = io.StringIO()
        saved, sys.stdout = sys.stdout, out          # (fat12 lists what it writes)
        try:
            vfd.fat12(img, t)
        finally:
            sys.stdout = saved
        files = {}
        for root, _, names in os.walk(t):
            for n in names:
                files[n.upper()] = open(os.path.join(root, n), 'rb').read()
        return files


def gather(source):
    """Every game file found under SOURCE, by its upper-case name."""
    files = {}
    for root, _, names in os.walk(source):
        for n in sorted(names):
            p = os.path.join(root, n)
            low = n.lower()
            if low.endswith(('.fdd', '.vfd')):
                files.update(_disk_files(open(p, 'rb').read()))
            elif low.endswith('.zip'):
                with zipfile.ZipFile(p) as z:
                    for e in z.namelist():
                        if e.lower().endswith(('.fdd', '.vfd')):
                            files.update(_disk_files(z.read(e)))
            else:
                files.setdefault(n.upper(), open(p, 'rb').read())
    return files


def archive(files):
    """The PD2DT archive's entries by name (PD2DT.IDX over PD2DT.000-005)."""
    with tempfile.TemporaryDirectory() as t:
        for n, d in files.items():
            if n.startswith('PD2DT.'):
                open(os.path.join(t, n), 'wb').write(d)
        idx = pd2dt.read_index(os.path.join(t, 'PD2DT.IDX'))
        blob = pd2dt.read_volumes(t)
    return {n: blob[o:o + s] for n, s, o in idx}


def data_segment(exe):
    """An MZ program's initialized data segment (DGROUP, from `mov dx, DGROUP` at the entry)
    up to the load module's end (the FBOV overlays after it are left out)."""
    hdr = struct.unpack_from('<H', exe, 8)[0] * 16
    last, pages = struct.unpack_from('<HH', exe, 2)
    end = pages * 512 - (512 - last if last else 0)
    ip, cs = struct.unpack_from('<HH', exe, 0x14)
    seg = struct.unpack_from('<H', exe, hdr + cs * 16 + ip + 1)[0]
    return exe[hdr + seg * 16:min(end, hdr + seg * 16 + 0x10000)]     # (one segment at most)


def _str(ds, p, n=64):
    return ds[p:p + n].split(b'\0')[0].decode('cp932', 'replace')


def _decoded(by_name, name):
    return [pd2dt.decode_chunk(c) if pd2dt.decode_chunk(c) is not None else c
            for c in pd2dt.split_pck(by_name[name])]


def _texts(raw):
    return [t.decode('cp932', 'replace') for t in raw.split(b'\0')] if raw else []


# --- the parts ----------------------------------------------------------------------------

def named_lists(names):
    part = lambda a, b: [names[i] if i < len(names) else '' for i in range(a, b)]
    return {'launcher_names': {str(i): v for i, v in enumerate(part(0, 96))},
            'launcher_codes': {str(i): v for i, v in enumerate(part(96, 192))},
            'launcher_short': part(192, 288), 'machine_names': part(288, 320),
            'machine_codes': part(320, 352), 'ammo_names': {str(i): v for i, v in enumerate(part(352, 448))},
            'ammo_long': part(448, 544), 'ammo_codes': part(544, 640), 'call_signs': names[640:]}


# BRIEF3's plan-screen texts that Pd2.exe holds the same (compared 2026-12-11, byte for byte),
# keyed by Pd2.exe's address so the engine's windows and translations (exe.csv) serve both:
# the lists' pointer tables DS 0x88C2-0x88DC (the bulk menu's scopes / actions / pool
# actions, the who-uses-what kinds, the system menu), FDC:4A7's buttons (DS:0x5E1E's two
# pairs), the roster's cells (1436:D) and 有 / 無.
BRIEF_TEXTS = {0x510444: 0x81FA, 0x51044C: 0x81FF, 0x510454: 0x8204, 0x51045C: 0x8209,
               0x5171DC: 0x95CC, 0x5171E0: 0x95CF, 0x5171E4: 0x95D2, 0x5171E8: 0x95D5,
               0x5171EC: 0x95C6, 0x5171F0: 0x95C9, 0x50CBB3: 0x5E10, 0x50CBB6: 0x5E13,
               0x5156C0: 0x8B76, 0x5158A8: 0x8FAE, 0x5158AC: 0x8FB1,
               0x5157A8: 0x8F0C,   # the armament's slot rows
               # the plan screen's headings (474:8's pages, the editor) and the plans' list title
               0x50E029: 0x62A8, 0x50E032: 0x62AE, 0x50E03B: 0x62B4, 0x50E046: 0x62BC, 0x50E053: 0x62C6,
               0x50E060: 0x62D0,
               0x514A98: 0x849D, 0x514AA4: 0x84A7}   # XMS : USE / unUSE (button 9)
# TACTICSn's texts Pd2.exe holds the same (compared 2026-12-14, byte for byte), by Pd2.exe's
# address: the reaction menu's two items (ovseg 0 0x12A1: a pointer pair, TACTICS3 DS:0x88C2)
# and its rows' format (TACTICS3 DS:0x88EC); each part's own addresses.
TACTICS_TEXTS = {1: {0x517860: 0x8982}, 2: {0x517860: 0x88E4}, 3: {0x517860: 0x88EC}}
# the melee window's texts (TACTICS3 ovseg 8 0x24 at DS:0x8DD0..; Pd2.exe 0x424B50's, the
# same bytes; parts 1 / 2 hold them 0x96 later / 8 earlier)
MELEE_TEXTS3 = {0x513EEC: 0x8DD0, 0x513EF8: 0x8DD9, 0x513F00: 0x8DE0, 0x513F08: 0x8DE7,
                0x513F18: 0x8DF7, 0x513F28: 0x8E07, 0x513F2C: 0x8E0B, 0x513F34: 0x8E10,
                0x513F3C: 0x8E16, 0x513F44: 0x8E1B, 0x513F48: 0x8E1F}
for _part, _d in ((1, 0x96), (2, -8), (3, 0)):
    TACTICS_TEXTS[_part].update({va: a + _d for va, a in MELEE_TEXTS3.items()})
TACTICS_TEXT_PTRS = {1: {0x517838: 0x8958, 0x517850: 0x895A}, 2: {0x517838: 0x88BA, 0x517850: 0x88BC},
                     3: {0x517838: 0x88C2, 0x517850: 0x88C4}}
AREA_TEXTS = {'enemy': {1: 0x911A, 2: 0x907C, 3: 0x9084},     # (the pushes in 7E4's area code)
              # the battle screen's hidden spot 24 (7E4:4D8: 5AC:5F5 on the version line)
              'version': {1: 0x890E, 2: 0x8870, 3: 0x8878},
              # part 3's call signs for the scripts' radio (DS:0x10A's three pointers)
              'sign.0': {1: 0x190, 3: 0x110}, 'sign.1': {1: 0x19B, 3: 0x11B}, 'sign.2': {1: 0x1A5, 3: 0x125},
              # part 1's mission 1 (ovseg 23 0x3B8), its AP digits written at bytes 9-10
              'p1m1.0': {1: 0x9398}, 'p1m1.1': {1: 0x93A6}, 'p1m1.2': {1: 0x93B4},
              # its mission 3 (ovseg 25 0x152: the digit at byte 10; DS:0x945E's two choices)
              'p1m3.0': {1: 0x9470}, 'p1m3.1': {1: 0x9462}, 'p1m3.2': {1: 0x947E},
              'p1m3.yield': {1: 0x948B}, 'p1m3.fight': {1: 0x949A},
              # its mission 4 (ovseg 26 0xA)
              'p1m4.0': {1: 0x94CC},
              # its mission 6 (ovseg 28 0x31, the search's AP digits at bytes 9-10)
              'p1m6.0': {1: 0x9556}, 'p1m6.1': {1: 0x9564},
              # its mission 7 (ovseg 29 0x39B, the call's AP digits at bytes 9-10)
              'p1m7.0': {1: 0x95CE},
              'agreed': {1: 0x7BB3},                                # DS:0x5EB8, the message window's
              'strike.allow': {1: 0x8B03}, 'strike.deny': {1: 0x8B0C},     # DS:0x8A2A, the strike event's
              # part 2's mission 1 (ovseg 23 0x269)
              'p2m1.0': {2: 0x967A},
              # its mission 2 (ovseg 24 0xA; DS:0x96F2's first choice)
              'p2m2.0': {2: 0x96E4}, 'p2m2.defuse': {2: 0x96F6},
              # its mission 3 (ovseg 25 0xA; DS:0x9736's first choice)
              'p2m3.0': {2: 0x9728}, 'p2m3.set': {2: 0x9749},
              # its mission 4 (ovseg 26 0xA; DS:0x97AE's first choice)
              'p2m4.0': {2: 0x9792}, 'p2m4.1': {2: 0x97A0}, 'p2m4.do': {2: 0x97B6},
              # its mission 5 (ovseg 27 0xA; DS:0x97FE's second choice)
              'p2m5.0': {2: 0x97F0}, 'p2m5.1': {2: 0x97E2}, 'p2m5.wait': {2: 0x980B},
              # its mission 6 (ovseg 28 0xA; DS:0x9864's first choice)
              'p2m6.0': {2: 0x9856}, 'p2m6.down': {2: 0x986C},
              # its mission 7 (ovseg 29 0xA; DS:0x9ABA's and 0x9ABE's first choices)
              'p2m7.0': {2: 0x9AAC}, 'p2m7.shut': {2: 0x9AC6}, 'p2m7.open': {2: 0x9AD0},
              # part 3's mission menu entries (ovseg 23 0xA, ovseg 25 0xA: DS:0x6040's texts)
              'p3m1.0': {3: 0x9350}, 'p3m1.1': {3: 0x935F}, 'p3m3': {3: 0x956C}}
BRIEF_LISTS = (0x510474, 0x51047C, 0x510488, 0x510494, 0x5104A0, 0x5104B4, 0x5104C8,
               0x5104D4, 0x5104E0, 0x5104EC, 0x5104F8, 0x510504, 0x510510, 0x51051C)


def brief_texts(files):
    """BRIEF3's plan-screen texts by the Pd2.exe address holding the same text."""
    ds = data_segment(files['BRIEF3.EXE'])
    out = {'%X' % va: _str(ds, a) for va, a in BRIEF_TEXTS.items()}
    for i, va in enumerate(BRIEF_LISTS):
        out['%X' % va] = _str(ds, struct.unpack_from('<H', ds, 0x88C2 + 2 * i)[0])
    return out


def tactics_texts(ds, part):
    """TACTICSn's texts by the Pd2.exe address holding the same text."""
    out = {'%X' % va: _str(ds, a) for va, a in TACTICS_TEXTS[part].items()}
    for va, a in TACTICS_TEXT_PTRS[part].items():
        out['%X' % va] = _str(ds, struct.unpack_from('<H', ds, a)[0])
    return out


def brief_names(files):
    """BRIEF3's name table (DS:0x57CC, TACTICSn's order; its armament lists' names): part 2's
    TACTICS2 differs from it (call signs, a launcher's spelling)."""
    ds = data_segment(files['BRIEF3.EXE'])
    ptrs = []
    p = 0x57CC
    while not ptrs or p < min(ptrs):
        ptrs.append(struct.unpack_from('<H', ds, p)[0])
        p += 2
    return [_str(ds, q) for q in ptrs]


def brief_ranks(files):
    """BRIEF3's 32 strings at the pointers DS:0x5D86 (its crew screen's ranks by +0xE & 0x1F:
    ranks 0-15, then the branch pointers DS:0x5DA6 at 16-23 and other data's after)."""
    ds = data_segment(files['BRIEF3.EXE'])
    return [_str(ds, struct.unpack_from('<H', ds, 0x5D86 + 2 * i)[0]) for i in range(32)]


def brief_data(files):
    """BRIEF3's DS:0x5DF0-0x5F3F ([0x5DF0, bytes]: every signed index): the signs "- +" (0x5E0C), the rank
    tables (AP 0x5E76, stats 0x5EB1, read at signed indices) for its pilot window."""
    ds = data_segment(files['BRIEF3.EXE'])
    return [0x5DF0, b64(ds[0x5DF0:0x5F40])]


def sjis_table():
    """Shift-JIS (cp932) to text, for the bytes the PC-98 programs build at run time (the
    save list's rows, the names a save holds): 'kana' the one-byte 0xA1-0xDF, 'pairs' a lead
    byte's (hex) 0x40-0xFC trails, '\u30fb' where cp932 has none."""
    def one(b):
        try:
            t = b.decode('cp932')
            return t if len(t) == 1 else '\u30fb'
        except UnicodeDecodeError:
            return '\u30fb'
    leads = list(range(0x81, 0xA0)) + list(range(0xE0, 0xFD))
    return {'kana': ''.join(one(bytes([c])) for c in range(0xA1, 0xE0)),
            'pairs': {'%02X' % a: ''.join(one(bytes([a, b])) for b in range(0x40, 0xFD)) for a in leads}}


MISSION_NAMES = {1: ('TACTICS1.EXE', 0x5EE0), 2: ('TACTICS2.EXE', 0x5ECE)}     # (BRIEFING.EXE 0x5EE9, BRIEF2 0x5EBB: the same)


def part_plan(files, plan, part):
    """brief_plan's strings with the part's own mission names (1-7)."""
    if part not in MISSION_NAMES:
        return plan
    exe, at = MISSION_NAMES[part]
    ds = data_segment(files[exe])
    ptrs = struct.unpack_from('<8H', ds, at)
    return dict(plan, missions=[_str(ds, q) for q in ptrs],
                missions_raw=[b64(ds[q:ds.index(b'\0', q)]) for q in ptrs])


def brief_plan(files):
    """BRIEF3's plan screen (474:8) strings: the mission names (DS:0x5E79 by DS:0x121, 0-3),
    the version line (DS:0x8350, button 8), the plans' list title (DS:0x62D0) and the
    pages' headings (DS:0x62A8 / 0x62AE / 0x62B4 / 0x62BC (unused) / 0x62C6)."""
    ds = data_segment(files['BRIEF3.EXE'])
    raw = [ds[q:ds.index(b'\0', q)] for q in struct.unpack_from('<4H', ds, 0x5E79)]
    return {'missions': [_str(ds, struct.unpack_from('<H', ds, 0x5E79 + 2 * i)[0]) for i in range(4)],
            # the names' bytes (BRIEF3's save copies them into the image, DS:0x122)
            'missions_raw': [b64(r) for r in raw],
            'version': ds[0x8350:0x8350 + 120].split(b'\0')[0].decode('cp932'),
            'list_title': _str(ds, 0x62D0),
            'headings': [_str(ds, a) for a in (0x62A8, 0x62AE, 0x62B4, 0x62BC, 0x62C6)],
            # the palette set on entry (F5D:D from DS:0x854C: 16 x B, R, G, 4 bits), as RGB 0-255
            'palette': [[ds[0x854C + 3 * i + 1] * 17, ds[0x854C + 3 * i + 2] * 17, ds[0x854C + 3 * i] * 17]
                        for i in range(16)]}


def _bmp_pal(w, h, px, pal):
    """an 8-bit BMP (bottom-up) of w x h indices, top row first, with a 256-entry palette"""
    stride = (w + 3) & ~3
    rows = b''.join(bytes(px[y * w:(y + 1) * w]) + bytes(stride - w) for y in range(h - 1, -1, -1))
    pb = b''.join(bytes((b, g, r, 0)) for r, g, b in pal)
    off = 14 + 40 + len(pb)
    head = b'BM' + struct.pack('<IHHI', off + len(rows), 0, 0, off)
    info = struct.pack('<IiiHHIIiiII', 40, w, h, 1, 8, 0, len(rows), 0, 0, 256, 0)
    return head + info + pb + rows


def export_plan_pictures(part, by_name, out):
    """The plan screen's pictures (12CC:1 from the .PCK named by the .ASK): SMAPn (the
    mission's map at (8, 0x20), by mission), MMAPn (the pages' small map at (0xB0, 0x50)),
    AMAPn (the area maps at (0x30, 0x48), 4 a mission): sprites over PLAN_G.GCP's palette
    (BRIEF3 DS:0x854C, the same 16 colours), written as 8-bit BMPs with the 16 colours at
    indices 10-25 (as Pd2.exe's DIB, for the XOR blinks)."""
    pal16 = gcp.palette_rgb(gcp.parse_header(by_name['PLAN_G.GCP']))
    pal = [(0, 0, 0)] * 10 + list(pal16) + [(0, 0, 0)] * (256 - 26)
    for kind in ('SMAP', 'MMAP', 'AMAP'):
        name = '%s%d.PCK' % (kind, part)
        if name not in by_name:
            continue
        d = os.path.join(out, 'adv%d' % part, 'images', kind.lower())
        os.makedirs(d, exist_ok=True)
        for i, c in enumerate(pd2dt.split_pck(by_name[name])):
            if not gcp.is_sprite(c):
                continue
            info, px = gcp.decode_sprite(c, pd2dt.lzss)
            with open(os.path.join(d, '%02d.bmp' % i), 'wb') as f:
                f.write(_bmp_pal(info['w'], info['h'], bytes(v + 10 for v in px), pal))


# REPORTn by part (CONTROL's names) and its roll colours' address (REPORT3's DS:0x88A4, moved
# in the other two builds)
REPORT_EXE = {1: 'REPORT.EXE', 2: 'REPORT2.EXE', 3: 'REPORT3.EXE'}
ROLL_PALETTE = {1: 0x8A5C, 2: 0x88A0, 3: 0x88A4}


def export_report_pictures(part, by_name, out, report=None):
    """REPORTn's pictures (8FC:9: a .gcp name with index -1 is the file, another index that
    entry of the same name's .pck; a .ask name its .pck's sprite), as the debrief view
    reads them (images/<dir>/NN.bmp): single, m_fail, gameover, kabe0, score_g (00), the
    cleared mission's M_CLRn.PCK entries (m_clr, by index: part 3 has only entry 2) and
    FACE.PCK's faces (face, by the crew's face byte; KABE0.GCP's palette, the screen's
    when the result cards draw them); CHARA / SCORE_N / SCORE_P.PCK's sprites (chara,
    score_n, score_p; SCORE_G.GCP's palette, the score screens'). 8-bit BMPs with the 16 colours at indices 0-15."""
    def pic(d):
        h, planes = gcp.decode(d)[:2]
        w, ht, px = gcp.to_indexed(h, planes)
        return w, ht, px, list(gcp.palette_rgb(h)) + [(0, 0, 0)] * 240

    def put(kind, i, w, h, px, pal):
        d = os.path.join(out, 'adv%d' % part, 'images', kind)
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, '%02d.bmp' % i), 'wb') as f:
            f.write(_bmp_pal(w, h, px, pal))
    for name in ('SINGLE', 'M_FAIL', 'GAMEOVER', 'KABE0', 'SCORE_G'):
        if name + '.GCP' in by_name:
            put(name.lower(), 0, *pic(by_name[name + '.GCP']))
    clr = 'M_CLR%d.PCK' % part
    for i, c in enumerate(pd2dt.split_pck(by_name[clr]) if clr in by_name else []):
        if gcp.is_gcp(c):
            put('m_clr', i, *pic(c))
    if 'FACE.PCK' in by_name and 'KABE0.GCP' in by_name:
        pal = list(gcp.palette_rgb(gcp.parse_header(by_name['KABE0.GCP']))) + [(0, 0, 0)] * 240
        for i, c in enumerate(pd2dt.split_pck(by_name['FACE.PCK'])):
            if gcp.is_sprite(c):
                info, px = gcp.decode_sprite(c, pd2dt.lzss)
                put('face', i, info['w'], info['h'], px, pal)
    # the ending (c3d:3): APD_STF0-3.GCP (apd_stf0 .. 3, entry 0), AD_END.PCK's pictures (ad_end
    # by entry) and S_ROLL.ASK's staff roll (roll 00: 0x22 bytes of plane B then 0x22 of R a
    # line, 272 px wide, its LZSS stream after the 4-byte size) in REPORTn's DS:0x88A4 colours
    # (ROLL_PALETTE: blue, red, green)
    for i in range(4):
        if 'APD_STF%d.GCP' % i in by_name:
            put('apd_stf%d' % i, 0, *pic(by_name['APD_STF%d.GCP' % i]))
    for i, c in enumerate(pd2dt.split_pck(by_name['AD_END.PCK']) if 'AD_END.PCK' in by_name else []):
        if gcp.is_gcp(c):
            put('ad_end', i, *pic(c))
    if 'S_ROLL.ASK' in by_name and report:
        ds = data_segment(report)
        at = ROLL_PALETTE[part]
        pal = [tuple(17 * ds[at + 3 * i + j] for j in (1, 2, 0)) for i in range(16)] + [(0, 0, 0)] * 240
        b = pd2dt.lzss(by_name['S_ROLL.ASK'][4:])
        w, h = 0x22 * 8, len(b) // 0x44
        px = bytearray(w * h)
        for y in range(h):
            for x in range(w):
                m = 0x80 >> (x & 7)
                px[y * w + x] = (1 if b[y * 0x44 + (x >> 3)] & m else 0) | (2 if b[y * 0x44 + 0x22 + (x >> 3)] & m else 0)
        put('roll', 0, w, h, px, pal)
    if 'SCORE_G.GCP' in by_name:
        # the score screens' sprites (c74:3: chara / score_n by the crew's face byte, score_p
        # the kill marks), drawn whole (no see-through colour) in score_g's palette
        pal = list(gcp.palette_rgb(gcp.parse_header(by_name['SCORE_G.GCP']))) + [(0, 0, 0)] * 240
        for kind in ('CHARA', 'SCORE_N', 'SCORE_P'):
            for i, c in enumerate(pd2dt.split_pck(by_name[kind + '.PCK']) if kind + '.PCK' in by_name else []):
                if gcp.is_sprite(c):
                    info, px = gcp.decode_sprite(c, pd2dt.lzss)
                    put(kind.lower(), i, info['w'], info['h'], px, pal)


def export_area_pictures(part, by_name, out):
    """TACTICS3 ovseg 18's area map (notes/areamap-draw.md): ido_g.gcp (the screen at (0,
    0)), ido_gb.gcp (the close button at (0x238, 0x180)) in the screen's palette (DS:0x8F70:
    PLAN_G.GCP's colours; 8-bit BMPs, colours 0-15) and koma.dat as it is (0x4047's 8 x 8
    glyphs, 32 bytes each: 8 rows of plane B, then R, G, I; bit 7 the leftmost pixel)."""
    if 'IDO_G.GCP' not in by_name:
        return
    pal = list(gcp.palette_rgb(gcp.parse_header(by_name['IDO_G.GCP']))) + [(0, 0, 0)] * 240

    def put(kind, i, w, h, px):
        d = os.path.join(out, 'adv%d' % part, 'images', kind)
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, '%02d.bmp' % i), 'wb') as f:
            f.write(_bmp_pal(w, h, px, pal))
    for name in ('IDO_G', 'IDO_GB'):
        if name + '.GCP' in by_name:
            hd, planes = gcp.decode(by_name[name + '.GCP'])[:2]
            put(name.lower(), 0, *gcp.to_indexed(hd, planes))
    if 'KOMA.DAT' in by_name:
        with open(os.path.join(out, 'adv%d' % part, 'koma.dat'), 'wb') as f:
            f.write(by_name['KOMA.DAT'])


# OPENING.EXE's pictures: a .PCK of four chunks, one a plane (its width in bytes, its height)
OPENING_PLANES = dict([('ADOPWI_' + k, (53, 328)) for k in '0123ABC'],
                      OP3MAI_1=(18, 400), OP3MAI_2=(16, 400), OP3MAI_3=(16, 400), OP3MAI_4=(80, 400),
                      OP3MAI_5=(64, 400), OP3MAI_6=(18, 400), OP_PL1=(14, 176), OP_PL2=(30, 176),
                      OP_PL3=(34, 96), OP_PL4=(16, 176), OP_PL5=(18, 160), OP_PL6=(24, 256),
                      OP_PL7=(20, 176), OP_PL8=(32, 400))
# APD_OP.PCK's names (width, height), the four planes one after the other in a chunk
OPENING_NAMES = [(0x90, 0x18), (0x90, 0x20), (0x100, 0x50), (0x100, 0x50), (0xE8, 0x20), (0xE8, 0x28), (0xE8, 0x28),
                 (0xE8, 0x28), (0xC0, 0x18), (0xC0, 0x28), (0xC0, 0x28), (0x90, 0x18), (0x90, 0x28)]


def _planes_px(planes, wb, h):
    """indices 0-15 from planes of wb bytes a line (plane n is bit n; None is empty)"""
    px = bytearray(8 * wb * h)
    for p, b in enumerate(planes):
        for i in range(wb * h) if b else ():
            v = b[i]
            for k in range(8) if v else ():
                if v & 0x80 >> k:
                    px[8 * i + k] |= 1 << p
    return px


def export_opening(by_name, out):
    """OPENING.EXE's pictures (adv/opening/<name>.bmp, 8-bit, colours 0-15): the full screens and
    the palettes alone (<name>_gcp), the planar pictures, APD_OP.PCK's names (apd_op_NN) and
    MOJI.PCK's three text strips (moji_N: 160 px wide, one bit a dot, drawn in plane 2)."""
    d = os.path.join(out, 'adv', 'opening')
    os.makedirs(d, exist_ok=True)

    def put(name, w, h, px, pal=()):
        with open(os.path.join(d, name.lower() + '.bmp'), 'wb') as f:
            f.write(_bmp_pal(w, h, px, list(pal) + [(0, 0, 0)] * (256 - len(pal))))
    for name in ('APD_OP', 'X4_PAL', 'KOKUPI3', 'KOKUPI4', 'OP3_MAI', 'OP_PL', 'OPHUAN3', '0OPHA3'):
        raw = by_name[name + '.GCP']
        hd, planes = gcp.decode(raw)[:2]
        w, h, px = gcp.to_indexed(hd, planes) if any(px for p in planes for px in p) else (8, 1, bytes(8))
        put(name + '_gcp', w, h, px, gcp.palette_rgb(hd))
    chunks = lambda n: [pd2dt.lzss(c[4:]) for c in pd2dt.split_pck(by_name[n + '.PCK'])]
    for name, (wb, h) in OPENING_PLANES.items():
        put(name, 8 * wb, h, _planes_px(chunks(name), wb, h))
    for i, (b, (w, h)) in enumerate(zip(chunks('APD_OP'), OPENING_NAMES)):
        n = w // 8 * h
        put('apd_op_%02d' % i, w, h, _planes_px([b[n * p:n * (p + 1)] for p in range(4)], w // 8, h))
    for i, b in enumerate(chunks('MOJI')):
        put('moji_%d' % i, 160, len(b) // 20, _planes_px([None, None, b], 20, len(b) // 20))


def export_shell(files, by_name, out):
    """PD2SHELL's campaign list (DS:0x13B: the three campaigns and the scenario select), the
    kinds (DS:0x158), the start question ("%sキャンペーン：%sを始めます"), the
    opening's (DS:0x36F), the extras (0x285), the listening room's tunes (0x398) and the
    scenarios' names (0x42E); KABE1.GCP, the wall behind these."""
    ds = data_segment(files['PD2SHELL.EXE'])
    ptr = lambda a, n: [_str(ds, struct.unpack_from('<H', ds, a + 2 * i)[0]) for i in range(n)]
    q = ds.find('キャンペーン：'.encode('cp932'))
    doc = {'campaigns': ptr(0x13B, 4), 'kinds': ptr(0x158, 3),
           'start': _str(ds, ds.rfind(b'\0', 0, q) + 1), 'opening': _str(ds, 0x36F),
           'extras': [_str(ds, a).replace('%aFF', '').strip() for a in (0x285, 0x293, 0x2A5)],
           'tunes': ds[0x398:ds.index(0, 0x398)].decode('cp932').split('\n'), 'scenario': _str(ds, 0x42E)}
    with open(os.path.join(out, 'adv', 'shell.json'), 'w', encoding='utf-8') as f:
        json.dump(doc, f, ensure_ascii=False)
    hd, planes = gcp.decode(by_name['KABE1.GCP'])[:2]
    w, h, px = gcp.to_indexed(hd, planes)
    with open(os.path.join(out, 'adv', 'kabe1.bmp'), 'wb') as f:
        f.write(_bmp_pal(w, h, px, list(gcp.palette_rgb(hd)) + [(0, 0, 0)] * 240))


def export_tables(part, exe, by_name, out, texts=None, bnames=None, bdata=None, branks=None, bplan=None, report=None):
    ds = data_segment(exe)
    s = SHIFT[part]
    mach = [ds[MACH - s + 31 * i: MACH - s + 31 * (i + 1)] for i in range(32)]
    laun = [ds[LAUN - s + 17 * i: LAUN - s + 17 * (i + 1)] for i in range(96)]
    ammo = [ds[AMMO - s + 11 * i: AMMO - s + 11 * (i + 1)] for i in range(96)]
    ptrs = []
    p = NAMES - s
    while not ptrs or p < min(ptrs):           # the pointer table runs up to its first string
        ptrs.append(struct.unpack_from('<H', ds, p)[0])
        p += 2
    given = struct.unpack_from('<38H', ds, CREW_NAMES[0] - s)
    family = struct.unpack_from('<38H', ds, CREW_NAMES[1] - s)
    doc = {
        'part': part,
        'machines': [b64(r) for r in mach],
        'launchers': [b64(pc98_launcher(r)) for r in laun],
        'ammo': [b64(pc98_ammo(r)) for r in ammo],
        'launchers_pc98': [b64(r) for r in laun],
        'ammo_pc98': [b64(r) for r in ammo],
        # TACTICSn DS:0x586E: 0 launchers, 96 launcher codes, 192 tags, 288 machines, 320
        # machine codes, 352 rounds, 448 round codes, 544 round tags, 640 call signs, ...
        'names': [_str(ds, q) for q in ptrs],
        'crew_names': [[_str(ds, given[i]), _str(ds, family[i])] for i in range(38)],
        'crew': b64(ds[CREW_TABLE - s: CREW_TABLE - s + 64 * 16]),
        'map_chg': [b64(c) for c in pd2dt.split_pck(by_name['MAP_CHG.PCK'])],
        'data_image': [0, b64(ds)],             # [DS offset, bytes], as pd2_import's
        # REPORTn's data segment (the debrief's record and name tables, rand's seed)
        'report_image': [0, b64(data_segment(report))] if report else [],
        # KABE0.GCP's 16 colours: REPORTn's screen under the result cards (their faces, windows)
        'report_palette': [list(c) for c in gcp.palette_rgb(gcp.parse_header(by_name['KABE0.GCP']))] if 'KABE0.GCP' in by_name else [],
        'score_palette': [list(c) for c in gcp.palette_rgb(gcp.parse_header(by_name['SCORE_G.GCP']))] if 'SCORE_G.GCP' in by_name else [],
        # the name table's parts by those indices, keyed as pd2_import's
        **named_lists([_str(ds, q) for q in ptrs]),
        # the plan screen's texts (BRIEF3's for every part until BRIEFING / BRIEF2 are read)
        'exe_text': {**(texts or {}), **tactics_texts(ds, part)},
        # TACTICSn's own texts: the area map's (ovseg 18; TACTICS3 DS:0x9084 "Enemy air group
        # ...") and part 3's mission menu entries
        'area_texts': {k: _str(ds, a[part], 128) for k, a in AREA_TEXTS.items() if part in a},
        'brief_names': bnames or [],
        'brief_data': bdata or [],
        'brief_ranks': branks or [],
        'brief_plan': bplan or {},
        'sjis': sjis_table(),
    }
    with open(os.path.join(out, 'tables', 'adv%d.json' % part), 'w', encoding='utf-8') as f:
        json.dump(doc, f, ensure_ascii=False)


def _roster(by_name):
    """The 27-crew starting roster: SAVEDATA.TMP from +260 (crews 0-26 by their name ids)."""
    for name in ('SAVEDATA.TMP', 'SAVEDATA.ORG'):
        save = by_name.get(name, b'')
        for off in range(max(0, len(save) - 16 * 27)):
            if all(save[off + 16 * i] == i for i in range(27)):
                return save[off:off + 16 * 27]
    return b''


def export_missions(part, by_name, out, pal):
    layers = {k: _decoded(by_name, f'MISSON{k}D.PCK') for k in 'SMHPC'}
    recs = pd2dt.split_pck(by_name[f'SCN_MIS{part}.PCK'])
    mes = _decoded(by_name, f'MES{part}.PCK')
    texts = missions.mission_texts(mes)
    inits = _decoded(by_name, f'INIT{part}.PCK')
    npcs = _decoded(by_name, f'NPC{part}.PCK')
    roster = _roster(by_name)
    base = os.path.join(out, 'adv%d' % part)
    os.makedirs(os.path.join(base, 'missions'), exist_ok=True)
    os.makedirs(os.path.join(base, 'maps'), exist_ok=True)
    for m in range(PARTS[part]):
        g = missions.global_mission(part, m)
        mhs, cp = missions.LAYER_TABLE_MHS[g] - 1, missions.LAYER_TABLE_CP[g] - 1
        w, h, img = missions.render_tactical(layers['M'][mhs], layers['C'][cp], layers['P'][cp])
        gcp.write_png(os.path.join(base, 'maps', f'm{m:02d}.png'), w, h, img, pal)
        gcp.write_png(os.path.join(base, 'maps', f't{m:02d}.png'), *missions.render_tiles(layers['C'][cp], layers['P'][cp]), pal)
        rec = recs[m]
        doc = {
            'campaign': 'adv%d' % part, 'part': part, 'mission': m,
            'record': b64(rec), 'parsed': missions.parse_mission(rec),
            'start_time': struct.unpack_from('<H', rec, 546)[0],
            'map_chunks': {'M_H_S': mhs, 'C_P': cp},
            'init': b64(inits[m]) if m < len(inits) else '',
            'npc': b64(npcs[m]) if m < len(npcs) else '',
            'roster': b64(roster),
            'S': b64(layers['S'][mhs]), 'M': b64(layers['M'][mhs]), 'H': b64(layers['H'][mhs]),
            'text': {i: t for i, t in texts[m]} if m < len(texts) else {},
        }
        with open(os.path.join(base, 'missions', f'm{m:02d}.json'), 'w', encoding='utf-8') as f:
            json.dump(doc, f, ensure_ascii=False)
    if part == 1:
        # mission 7's second map (TACTICS1 ovseg 29 0x2C6E: chunk 8, no mission's own)
        k = 7
        w, h, img = missions.render_tactical(layers['M'][k], layers['C'][k], layers['P'][k])
        gcp.write_png(os.path.join(base, 'maps', f'm{k:02d}.png'), w, h, img, pal)
        gcp.write_png(os.path.join(base, 'maps', f't{k:02d}.png'), *missions.render_tiles(layers['C'][k], layers['P'][k]), pal)
        doc = {'campaign': 'adv1', 'part': 1, 'map_only': True, 'map_chunks': {'M_H_S': k, 'C_P': k},
               'S': b64(layers['S'][k]), 'M': b64(layers['M'][k]), 'H': b64(layers['H'][k])}
        with open(os.path.join(base, 'missions', f'm{k:02d}.json'), 'w', encoding='utf-8') as f:
            json.dump(doc, f)


def export_units(part, by_name, out, pal):
    """adv<n>/units.json: the map sprites as TACTICSn reads them (res CAE:4, part 3's
    address): MUNIT.PCK's entries (sets 0-7), TUNIT.PCK's (8-0x18), HUNIT.SLD's 0xC00-byte
    blocks (0x19 on), each six 0x200-byte frames of a mask and three planes; the smoke
    KIRI.SLD; the battle's 16 colours (HEX_G.GCP's palette), as pd2_import's units.json
    with the palette added."""
    units = {}
    for key, name in (('m', 'MUNIT.PCK'), ('t', 'TUNIT.PCK')):
        units[key] = [b64(pd2dt.decode_chunk(c) or b'') for c in pd2dt.split_pck(by_name[name])]
    h = pd2dt.decode_chunk(by_name['HUNIT.SLD']) or b''
    units['h'] = [b64(h[i:i + 0xC00]) for i in range(0, len(h), 0xC00)]
    units['kiri'] = b64(pd2dt.decode_chunk(by_name['KIRI.SLD']) or b'')
    units['palette'] = [list(c) for c in pal]
    os.makedirs(os.path.join(out, 'adv%d' % part), exist_ok=True)
    json.dump(units, open(os.path.join(out, 'adv%d' % part, 'units.json'), 'w'))


def export_messages(part, by_name, out):
    doc = {'mes': [_texts(c) for c in _decoded(by_name, f'MES{part}.PCK')],
           'wmes': [_texts(c) for c in _decoded(by_name, f'WMES{part}.PCK')],
           'rmes': _texts(pd2dt.decode_chunk(by_name[f'RMES{part}.SLD'])),
           'mes0': _texts(pd2dt.decode_chunk(by_name['MES0.SLD']))}
    with open(os.path.join(out, 'adv%d' % part, 'messages.json'), 'w', encoding='utf-8') as f:
        json.dump(doc, f, ensure_ascii=False)


def default_out():
    if os.name == 'nt':
        return os.path.join(os.environ['APPDATA'], 'Godot', 'app_userdata', 'OpenPD2', 'import')
    return os.path.expanduser('~/.local/share/godot/app_userdata/OpenPD2/import')


SAVE_BASE, SAVE_SIZE = 0x11C, 0x47B8     # BRIEFn's DS:0x11C .. 0x48D4 (the CRC word last)
SAVE_SIGN = b'PD2DTRB\0'


def save_crc(d):
    """The saves' CRC (BRIEF3 1940:6, MAKEINIT 19B5:E): CRC-16 polynomial 0x1021 over the
    image, its first two bytes the initial register; a good image (its last word the CRC)
    gives 0."""
    ax = (d[0] << 8) | d[1]
    for b in d[2:]:
        for i in range(8):
            c = ax >> 15
            ax = ((ax << 1) | ((b >> (7 - i)) & 1)) & 0xFFFF
            if c:
                ax ^= 0x1021
    return ax


def decode_save(raw):
    """A PC-98 save (SAVEDATA.ORG, .TMP, the slots): the 8-byte signature, then the image
    XORed with one byte that BRIEFn takes from the file's time (154B:566: seconds / 2 +
    minutes + hours). The archive keeps no time, so the key is the one the CRC accepts."""
    if raw[:8] != SAVE_SIGN or len(raw) < 8 + SAVE_SIZE:
        raise ValueError('not a PC-98 save')
    body = raw[8:8 + SAVE_SIZE]
    for k in range(256):
        d = bytes(x ^ k for x in body)
        if save_crc(d) == 0:
            return d
    raise ValueError('save CRC fails with every key')


def export_save(files, by_name, out):
    doc = {'base': SAVE_BASE, 'image': b64(decode_save(by_name['SAVEDATA.ORG'])),
           'makeinit_sha256': hashlib.sha256(files['MAKEINIT.EXE']).hexdigest(),
           'makeinit_ds': b64(data_segment(files['MAKEINIT.EXE']))}
    with open(os.path.join(out, 'adv', 'save.json'), 'w', encoding='utf-8') as f:
        json.dump(doc, f)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('source')
    ap.add_argument('--out', default=default_out())
    ap.add_argument('--fluidsynth', help='fluidsynth executable to render the music (default: on PATH)')
    ap.add_argument('--soundfont', help="SoundFont for the music (default: Windows' gm.dls)")
    ap.add_argument('--windows', help="Advanced's Windows CD (image, or a folder with its files) for its recorded tunes")
    a = ap.parse_args()
    files = gather(a.source)
    found = {}
    for part in PARTS:
        exe = files.get('TACTICS%d.EXE' % part)
        if exe is None:
            raise SystemExit('TACTICS%d.EXE not found under %s' % (part, a.source))
        h = hashlib.sha256(exe).hexdigest()
        if h not in KNOWN:
            raise SystemExit('unknown TACTICS%d.EXE (SHA-256 %s): only the versions in versions.json'
                             ' are supported' % (part, h))
        found[part] = (h, KNOWN[h])
    by_name = archive(files)
    pal = gcp.palette_rgb(gcp.parse_header(by_name['HEX_G.GCP']))
    os.makedirs(os.path.join(a.out, 'tables'), exist_ok=True)
    os.makedirs(os.path.join(a.out, 'adv'), exist_ok=True)
    texts, bnames, bdata, branks = brief_texts(files), brief_names(files), brief_data(files), brief_ranks(files)
    bplan = brief_plan(files)
    for part in PARTS:
        export_tables(part, files['TACTICS%d.EXE' % part], by_name, a.out, texts, bnames, bdata, branks,
                      part_plan(files, bplan, part),
                      files.get(REPORT_EXE[part]))
        export_missions(part, by_name, a.out, pal)
        export_plan_pictures(part, by_name, a.out)
        export_report_pictures(part, by_name, a.out, files.get(REPORT_EXE[part]))
        export_area_pictures(part, by_name, a.out)
        export_messages(part, by_name, a.out)
        export_units(part, by_name, a.out, pal)
    export_save(files, by_name, a.out)
    export_shell(files, by_name, a.out)
    export_opening(by_name, a.out)
    adv_music.export({**by_name, **{n: files[n] for n in ('EMI.COM',) if n in files}}, a.out, a.fluidsynth, a.soundfont,
                     a.windows)
    manifest = {'format': 1, 'parts': {p: {'tactics_sha256': h, 'version': v, 'missions': PARTS[p]}
                                       for p, (h, v) in found.items()}}
    json.dump(manifest, open(os.path.join(a.out, 'adv', 'manifest.json'), 'w'), indent=1)
    print('imported Advanced POWER DoLLS 2: parts %s into %s' % (sorted(found), a.out))


if __name__ == '__main__':
    main()
