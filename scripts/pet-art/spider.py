"""Spider: seen from above, faces right (the engine rotates it to its direction of travel)."""
from lib import *
P = {'k': (0.09,0.07,0.1), 'b': (0.27,0.22,0.3), 'm': (0.45,0.38,0.5), 'w': (1,1,1), 'r': (0.9,0.35,0.4), 'p': (0.96,0.6,0.68)}
W, H = 19, 15
CY = 7

def line(c, a, b, ch='k'):
    (x0, y0), (x1, y1) = a, b
    n = max(abs(x1 - x0), abs(y1 - y0), 1)
    for i in range(n + 1):
        c.px(round(x0 + (x1 - x0) * i / n), round(y0 + (y1 - y0) * i / n), ch)

# Legs on the upper side (the lower side is mirrored): root, knee, tip; y is the distance from the middle of the body.
# Each leg's three step states: back (-1), middle (0), forward (+1). Legs stay in their own zone and do not cross.
STEPS = [
    {-1: [(13, 2), (15, 4), (16, 6)], 0: [(13, 2), (15, 4), (17, 5)], 1: [(13, 2), (16, 3), (18, 4)]},
    {-1: [(12, 3), (13, 5), (13, 7)], 0: [(12, 3), (13, 5), (14, 7)], 1: [(12, 3), (14, 5), (15, 7)]},
    {-1: [(11, 3), (10, 5), (8, 7)], 0: [(11, 3), (10, 5), (9, 7)], 1: [(11, 3), (10, 5), (10, 7)]},
    {-1: [(10, 2), (7, 4), (4, 5)], 0: [(10, 2), (8, 4), (5, 6)], 1: [(10, 2), (8, 4), (6, 6)]},
]
CURL = [[(13, 2), (15, 3), (15, 4)], [(12, 3), (13, 4), (13, 5)], [(11, 3), (10, 4), (10, 5)], [(10, 2), (8, 3), (8, 4)]]
SPREAD = [[(13, 2), (16, 4), (18, 6)], [(12, 3), (14, 6), (15, 7)], [(11, 3), (9, 6), (8, 7)], [(10, 2), (6, 4), (3, 6)]]
RAISED = [(13, 2), (15, 2), (17, 1)]

def frame(phase=0, curl=0, spread=0, face='n', raise_front=0, bounce=0):
    """phase: +1/-1 tripod walking step; curl: legs tuck in (sleep); spread: legs splay outward (startle)."""
    c = C(W, H)
    for side in (-1, 1):
        for i in range(4):
            group = 1 if (i % 2 == 0) == (side < 0) else -1
            if curl: pts = CURL[i]
            elif spread: pts = SPREAD[i]
            elif i == 0 and raise_front: pts = RAISED
            else: pts = STEPS[i][phase * group]
            pts = [(x, CY + side * y) for x, y in pts]
            line(c, pts[0], pts[1]); line(c, pts[1], pts[2])
    # body: rear abdomen (large oval) + head
    abdomen = [
     "..kkkk..",
     ".kbbbbk.",
     "kbmbbmbk",
     "kbbmmbbk",
     "kbmbbmbk",
     ".kbbbbk.",
     "..kkkk..",
    ]
    head = [
     ".kkk.",
     "kbbbk",
     "kbbwk" if face == 'n' else ("kbbkk" if face == 's' else "kbbpk"),
     "kbbbk",
     "kbbwk" if face == 'n' else ("kbbkk" if face == 's' else "kbbpk"),
     "kbbbk",
     ".kkk.",
    ]
    c.put(abdomen, 3, CY - 3 + bounce)
    c.put(head, 10, CY - 3)
    c.put(["k", "k"], 15, CY - 1); c.put(["k"], 15, CY + 1)  # mouthparts
    return c.rows()

F = frame
A = dict(
 idle=[F(), F(), F(), F(), F(raise_front=1), F(), F(), F()],
 walk=[F(1), F(0), F(-1), F(0)],
 run=[F(1), F(-1)],
 sit=[F(), F(), F(face='s'), F()],
 sleep=[F(curl=1, face='s')],
 lie=[F(curl=1)],
 groom=[F(raise_front=1), F(), F(raise_front=1), F(face='s')],
 love=[F(face='h'), F(face='h', phase=1), F(face='h'), F(face='h', phase=-1)],
 scared=[F(spread=1), F(spread=1, phase=1)],
 dance=[F(raise_front=1, face='h'), F(phase=1, face='h'), F(raise_front=1, face='h'), F(phase=-1, face='h')],
 dragged=[F(spread=1), F(1), F(spread=1), F(-1)],
)
if __name__ == '__main__':
    import sys
    keys = sys.argv[1].split(',') if len(sys.argv) > 1 else list(A)
    png('spider.png', [A[k] for k in keys], P, scale=8)
