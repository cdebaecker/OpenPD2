"""Convert VFD1.00 (FDD.EXE) PC-98 floppy images to raw and list/extract FAT12 files."""
import sys, struct, os

def vfd_to_raw(data):
    assert data[:8] == b'VFD1.00\0'
    # sector table starts at 0xDC, 12 bytes per entry: C H R N fill ? ? ? offset(4)
    secs = {}
    p = 0xDC
    while p < 0xDC + 160*26*12:
        c, h, r, n, fill = data[p], data[p+1], data[p+2], data[p+3], data[p+4]
        off = struct.unpack_from('<I', data, p+8)[0]
        if c == 0xFF:
            p += 12; continue
        size = 128 << n
        if off == 0xFFFFFFFF:
            body = bytes([fill]) * size
        else:
            body = data[off:off+size]
        secs[(c, h, r)] = body
        p += 12
    keys = sorted(secs)
    return keys, secs

def raw_image(keys, secs):
    # only 1024-byte sector tracks (2HD PC-98: 77 cyl, 2 heads, 8 sectors x 1024)
    out = bytearray()
    for k in keys:
        out += secs[k]
    return bytes(out)

def fat12(img, outdir=None):
    bps = struct.unpack_from('<H', img, 11)[0]
    spc = img[13]; res = struct.unpack_from('<H', img, 14)[0]
    nf = img[16]; nroot = struct.unpack_from('<H', img, 17)[0]
    spf = struct.unpack_from('<H', img, 22)[0]
    fat = img[res*bps:(res+spf)*bps]
    root = (res + nf*spf) * bps
    data0 = root + nroot*32
    data0 = ((data0 + bps - 1)//bps)*bps
    def chain(cl):
        while 2 <= cl < 0xFF8:
            yield cl
            o = cl*3//2
            v = fat[o] | fat[o+1] << 8
            cl = (v >> 4) if cl & 1 else (v & 0xFFF)
    def walk(off, count, path):
        for i in range(count):
            e = img[off+i*32: off+i*32+32]
            if e[0] in (0, 0xE5) or e[11] == 0x0F or e[11] & 8:
                continue
            name = e[:8].decode('cp932', 'replace').rstrip()
            ext = e[8:11].decode('cp932', 'replace').rstrip()
            fn = name + ('.' + ext if ext else '')
            if fn in ('.', '..'): continue
            cl = struct.unpack_from('<H', e, 26)[0]
            sz = struct.unpack_from('<I', e, 28)[0]
            if e[11] & 0x10:
                buf = b''.join(img[data0+(c-2)*spc*bps: data0+(c-1)*spc*bps] for c in chain(cl))
                walk_buf(buf, path + fn + '/')
            else:
                print(f'{path}{fn}\t{sz}')
                if outdir:
                    buf = b''.join(img[data0+(c-2)*spc*bps: data0+(c-1)*spc*bps] for c in chain(cl))[:sz]
                    d = os.path.join(outdir, path)
                    os.makedirs(d, exist_ok=True)
                    open(os.path.join(d, fn), 'wb').write(buf)
    def walk_buf(buf, path):
        nonlocal img
        saved = img
        img = buf
        walk(0, len(buf)//32, path)
        img = saved
    # directories in buf: need data offsets from original image; handle via closure trick
    walk(root, nroot, '')

if __name__ == '__main__':
    for f in sys.argv[2:]:
        keys, secs = vfd_to_raw(open(f, 'rb').read())
        img = raw_image(keys, secs)
        print('==', os.path.basename(f), len(keys), 'sectors', len(img), 'bytes')
        try:
            fat12(img, sys.argv[1])
        except Exception as ex:
            print('  FAT parse failed:', ex)
