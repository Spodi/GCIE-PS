"""Builds small synthetic GameCube test images (GCM with embedded TGCs, a GCM with ROMs in every byte order, and a
standalone TGC).

Usage: python3 -I mkimg.py <outdir>

The ROMs are random data with a plausible N64 header. Used by Test-Build.ps1.
"""
import os
import struct
import sys


def rom(name, code):
    h = bytearray(0x40)
    h[0:4] = bytes([0x80, 0x37, 0x12, 0x40])
    h[4:8] = struct.pack('>I', 0x0F)
    h[8:12] = struct.pack('>I', 0x80000400)
    h[12:16] = bytes([0, 0, 20, ord('K')])
    h[0x20:0x34] = name.encode('ascii').ljust(20, b' ')
    h[0x3B:0x3F] = code.encode('ascii')
    return bytes(h) + os.urandom(4096 - 0x40)


def build_fst(tree, offsets):
    """tree: list of (name, children|bytes). offsets: name-path -> absolute (stored) offset.
    Returns (fst bytes, list of (path, data))."""
    entries = []
    names = bytearray()
    files = []

    def add_name(n):
        off = len(names)
        names.extend(n.encode('shift_jis') + b'\0')
        return off

    entries.append(None)  # root placeholder

    def walk(items, parent, prefix):
        for name, val in items:
            if isinstance(val, list):
                idx = len(entries)
                entries.append(['d', add_name(name), parent, 0])
                walk(val, idx, prefix + name + '/')
                entries[idx][3] = len(entries)
            else:
                path = prefix + name
                entries.append(['f', add_name(name), offsets[path], len(val)])
                files.append((path, val))

    walk(tree, 0, '')
    out = bytearray(struct.pack('>BBHII', 1, 0, 0, 0, len(entries)))
    for e in entries[1:]:
        flag = 1 if e[0] == 'd' else 0
        out += struct.pack('>I', (flag << 24) | e[1]) + struct.pack('>II', e[2], e[3])
    return bytes(out + names), files


def layout(tree, base, align=0x100):
    offsets = {}
    pos = base

    def walk(items, prefix):
        nonlocal pos
        for name, val in items:
            if isinstance(val, list):
                walk(val, prefix + name + '/')
            else:
                pos = (pos + align - 1) // align * align
                offsets[prefix + name] = pos
                pos += len(val)

    walk(tree, '')
    return offsets, pos


def tgc(tree):
    """Standalone TGC bytes. File area is virtual at 0x10000000."""
    virt = 0x10000000
    # FST at 0x100 relative; compute size first with dummy offsets
    offs0, _ = layout(tree, 0)
    fst0, _ = build_fst(tree, {k: 0 for k in offs0})
    fst_off = 0x100
    area = (fst_off + len(fst0) + 0x7FFF) // 0x8000 * 0x8000
    offs, end = layout(tree, virt)
    fst, files = build_fst(tree, offs)
    img = bytearray(end - virt + area)
    hdr = bytearray(0x38)
    hdr[0:4] = bytes([0xAE, 0x0F, 0x38, 0xA2])
    struct.pack_into('>I', hdr, 8, 0x8000)
    struct.pack_into('>III', hdr, 0x10, fst_off, len(fst), len(fst))
    struct.pack_into('>I', hdr, 0x24, area)
    struct.pack_into('>I', hdr, 0x34, virt)
    img[0:0x38] = hdr
    img[fst_off:fst_off + len(fst)] = fst
    for path, data in files:
        o = offs[path] - virt + area
        img[o:o + len(data)] = data
    return bytes(img)


def gcm(tree, code=b'GZLP', name='TEST DISC'):
    offs0, _ = layout(tree, 0)
    fst0, _ = build_fst(tree, {k: 0 for k in offs0})
    fst_off = 0x2440
    base = (fst_off + len(fst0) + 0x7FFF) // 0x8000 * 0x8000
    offs, end = layout(tree, base, 0x8000)
    fst, files = build_fst(tree, offs)
    img = bytearray(end)
    img[0:4] = code
    img[4:6] = b'01'
    img[0x1C:0x20] = bytes([0xC2, 0x33, 0x9F, 0x3D])
    nm = name.encode('shift_jis')
    img[0x20:0x20 + len(nm)] = nm
    struct.pack_into('>III', img, 0x424, fst_off, len(fst), len(fst))
    img[fst_off:fst_off + len(fst)] = fst
    for path, data in files:
        img[offs[path]:offs[path] + len(data)] = data
    return bytes(img)


out = sys.argv[1]
os.makedirs(out, exist_ok=True)
inner = [('zlp_f.n64', rom('THE LEGEND OF ZELDA', 'NZLP')), ('sub', [('a.bin', os.urandom(300))])]
nested = [('deep.tgc', tgc([('urazlp_f.n64', rom('ZELDA MASTER QUEST', 'NZLP'))])), ('x.txt', b'hello')]
tree = [
    ('opening.bnr', os.urandom(6496)),
    ('tgc', [
        ('zelda.tgc', tgc(inner)),
        ('Nested.TGC', tgc(nested)),
        ('broken.tgc', b'\0' * 0x100),
    ]),
    ('ファイル', [('日本語.txt', 'テスト'.encode('utf-8'))]),
    ('zelda2e.n64', rom('ZELDA MAJORA\'S MASK', 'NZSE')),
]
with open(os.path.join(out, 'test.gcm'), 'wb') as f:
    f.write(gcm(tree, name='ゼルダ テスト'))
# ROMs in every byte order, named with the wrong extension, to test the extension by content
big = rom('ZELDA BYTE ORDER', 'NZLE')
swapped = b''.join(big[i + 1:i + 2] + big[i:i + 1] for i in range(0, len(big), 2))
words = b''.join(big[i:i + 4][::-1] for i in range(0, len(big), 4))
rom_tree = [
    ('native.v64', big),            # big-endian -> .z64
    ('swapped.n64', swapped),       # byte-swapped -> .v64
    ('words.z64', words),           # word-swapped -> .n64
    ('unknown.n64', b'\0' * 4096),  # unknown -> stays .n64
]
with open(os.path.join(out, 'roms.gcm'), 'wb') as f:
    f.write(gcm(rom_tree, name='ROM TEST'))
with open(os.path.join(out, 'standalone.tgc'), 'wb') as f:
    f.write(tgc(inner))
print('ok')
