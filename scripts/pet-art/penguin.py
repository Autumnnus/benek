from lib import *
P = {'k': (0.07,0.07,0.1), 'b': (0.2,0.23,0.33), 'w': (0.97,0.97,0.95), 'y': (0.98,0.62,0.16), 'e': (0.07,0.07,0.1), 'p': (0.96,0.6,0.66), 'g': (0.85,0.85,0.88)}
W, H = 13, 14
def body(flipper='down', face='n', feet='both', dx=0, dy=0, tilt=0):
    c = C(W, H)
    eye = {'n': "kbbbwek..", 'b': "kbbbkkk..", 'h': "kbbbkbk..", 'w': "kbbweek..", 's': "kbbbbkk.."}[face]
    g = [
     "....kkkk.....",
     "...kbbbbk....",
     "..kbbbbbbk...",
     "..k" + eye[1:] + "..",
     "..kbbbbbbyyy.",
     "..kbbbwwkyy..",
     ".kbbbwwwwk...",
     ".kbbwwwwwwk..",
     ".kbbwwwwwwk..",
     ".kbbwwwwwwk..",
     ".kbbwwwwwwk..",
     "..kbbwwwwk...",
     "...kkkkkk....",
    ]
    g = [r.ljust(W, '.')[:W] for r in g]
    if face == 'h': g[5] = g[5][:9] + 'p' + g[5][10:]
    for i, r in enumerate(g):
        sh = round(tilt * (6 - i) / 6)
        c.put([r], dx + sh, dy + i)
    # kanat
    fl = {'down': [(1, 7), (0, 8), (0, 9)], 'out': [(0, 6), (-1, 7), (-2, 7)], 'up': [(0, 6), (0, 5), (-1, 4)], 'mid': [(0, 7), (-1, 8), (-1, 8)]}[flipper]
    for x, y in fl:
        c.px(dx + x + 1, dy + y, 'b'); c.px(dx + x, dy + y, 'k')
    fy = 13
    if feet in ('both', 'left'): c.put(["yyy"], 3 + dx, fy) if feet == 'both' or True else None
    if feet in ('both', 'right'): c.put(["yyy"], 6 + dx, fy)
    if feet == 'left': c.put(["yyy"], 6 + dx, fy - 1)
    if feet == 'right': c.put(["yyy"], 3 + dx, fy - 1)
    return c.rows()
def slide(phase=0, face='n'):
    c = C(W, H)
    g = [
     "...kkkk......",
     ".kkbbbbkkk...",
     "kbbbbbbbbbkk.",
     "kbbbbbbbbbwek",
     "kwwwwwwwwbbyy",
     ".kwwwwwwwwkk.",
     "..kkkkkkkk...",
    ]
    c.put(g, 0, 7)
    c.put(["yy"], -1 if phase else 0, 11)
    c.put(["kbb", "kkb"] if phase else ["kb.", ".kb"], 4, 6 + phase)
    return c.rows()
B = body
A = dict(
 idle=[B(), B(), B(), B(face='b'), B(), B(flipper='mid'), B(), B()],
 sit=[B(), B(face='b'), B(), B()],
 walk=[B(feet='left', tilt=-1, dx=-0), B(flipper='mid'), B(feet='right', tilt=1), B(flipper='mid')],
 run=[slide(0), slide(1)],
 sleep=[B(face='s', dy=1), B(face='s', dy=1), B(face='s', dy=1, flipper='mid')],
 groom=[B(face='b', flipper='out', tilt=-1), B(face='b', flipper='mid', tilt=-1)],
 jump=[B(flipper='up', feet='left', dy=-1)],
 fall=[B(flipper='up', face='w')],
 land=[B(flipper='out', dy=1)],
 love=[B(face='h'), B(face='h', flipper='mid'), B(face='h', tilt=1), B(face='h', flipper='mid', tilt=-1)],
 scared=[B(face='w', flipper='out'), B(face='w', flipper='up', dy=-1)],
 dance=[B(face='h', flipper='up', tilt=-1), B(face='h', flipper='out'), B(face='h', flipper='up', tilt=1), B(face='h', flipper='mid')],
 dragged=[B(face='w', flipper='up', feet='left'), B(face='w', flipper='out', feet='right')],
)
if __name__ == '__main__':
    import sys
    keys = sys.argv[1].split(',') if len(sys.argv) > 1 else list(A)
    png('penguin.png', [A[k] for k in keys], P, scale=8)
