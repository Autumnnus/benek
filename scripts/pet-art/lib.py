import zlib, struct

class C:
    def __init__(s, w, h): s.w, s.h = w, h; s.g = [['.'] * w for _ in range(h)]
    def put(s, lines, x, y):
        for r, line in enumerate(lines):
            for c, ch in enumerate(line):
                X, Y = x + c, y + r
                if ch != '.' and 0 <= X < s.w and 0 <= Y < s.h: s.g[Y][X] = ch
        return s
    def px(s, x, y, ch):
        if 0 <= x < s.w and 0 <= y < s.h: s.g[y][x] = ch
        return s
    def rows(s): return [''.join(r) for r in s.g]

def png(path, frames_rows, palette, scale=6, gap=4):
    # frames_rows: list of rows (each a list of frames grids)
    cw = max(len(f[0]) for row in frames_rows for f in row); ch = max(len(f) for row in frames_rows for f in row)
    cols = max(len(r) for r in frames_rows)
    W = cols * (cw * scale + gap) + gap; H = len(frames_rows) * (ch * scale + gap) + gap
    img = [[(40, 40, 44)] * W for _ in range(H)]
    for ri, row in enumerate(frames_rows):
        for fi, f in enumerate(row):
            ox = gap + fi * (cw * scale + gap); oy = gap + ri * (ch * scale + gap)
            for y in range(ch * scale):
                for x in range(cw * scale):
                    img[oy + y][ox + x] = (82, 82, 88) if ((x // scale + y // scale) % 2) else (90, 90, 96)
            off = ch - len(f)
            for y, line in enumerate(f):
                for x, c in enumerate(line):
                    if c in palette:
                        col = tuple(int(v * 255) for v in palette[c])
                        for yy in range(scale):
                            for xx in range(scale):
                                img[oy + (y + off) * scale + yy][ox + x * scale + xx] = col
    raw = b''.join(b'\x00' + bytes(sum(row, ())) for row in img)
    def chunk(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
