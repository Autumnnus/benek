"""Enemies of the raid event: slime, skeleton, bat, shade, bug and boss (king slime).

Same style as the built-in pets: small pixel art, dark outline, few colors. All face right
(the engine flips them to the direction of travel). Each enemy has a move cycle (move) and a hit frame (hit);
the engine plays the vanishing. The outline is added automatically: drawings only contain the inner colors.

Preview: python3 scripts/pet-art/enemies.py  →  enemies.png (side by side with the pets)
"""
from lib import *


def outline(c, ch='k'):
    """Puts the outline on empty pixels next to filled ones."""
    g = [r[:] for r in c.g]
    for y in range(c.h):
        for x in range(c.w):
            if g[y][x] != '.':
                continue
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                X, Y = x + dx, y + dy
                if 0 <= X < c.w and 0 <= Y < c.h and g[Y][X] not in '.' + ch:
                    c.g[y][x] = ch
                    break
    return c


def ellipse(c, cx, cy, rx, ry, ch, ymax=None):
    for y in range(c.h):
        for x in range(c.w):
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1 and (ymax is None or y <= ymax):
                c.px(x, y, ch)


def drawn(rows, w, h, x=1, y=1):
    return outline(C(w, h).put(rows, x, y)).rows()


# --- Slime: bounces in -------------------------------------------------
SLIME_P = {'k': (0.10, 0.22, 0.14), 'g': (0.42, 0.80, 0.38), 'l': (0.74, 0.95, 0.62), 'd': (0.28, 0.62, 0.30), 'e': (0.08, 0.12, 0.10)}

def slime(squash=0.0, lift=0, face='n', w=16, h=17, base=15):
    c = C(w, h)
    rx, ry = 5.2 + squash * 1.6, 4.4 - squash * 1.5
    floor = base - lift
    cy = floor - ry + 0.6
    ellipse(c, 7.5, cy, rx, ry, 'g', ymax=floor)
    # darker at the bottom, highlight on top
    for x in range(w):
        if c.g[floor][x] == 'g': c.g[floor][x] = 'd'
    top = round(cy - ry + 1.4)
    c.px(5, top, 'l'); c.px(6, top, 'l'); c.px(4, top + 1, 'l')
    eye = round(cy - 0.2)
    if face == 'x':                      # hit: eyes squint
        for x in (8, 9, 11, 12): c.px(x, eye, 'e')
    else:
        for x in (9, 12): c.px(x, eye, 'e'); c.px(x, eye - 1, 'e')
        c.px(10, eye + 2, 'e'); c.px(11, eye + 2, 'e')   # mouth
    return outline(c).rows()

SLIME = dict(move=[slime(0.9), slime(0.0), slime(-0.7, lift=3), slime(0.0, lift=1)], hit=[slime(1.3, face='x')])


# --- Boss: king slime ----------------------------------------------------
BOSS_P = {'k': (0.16, 0.10, 0.22), 'g': (0.62, 0.42, 0.86), 'l': (0.84, 0.72, 0.98), 'd': (0.46, 0.28, 0.70),
          'e': (0.10, 0.06, 0.14), 'y': (0.99, 0.82, 0.25), 'r': (0.90, 0.30, 0.34), 'w': (1, 1, 1)}

def boss(squash=0.0, lift=0, face='n', w=26, h=29, base=27):
    c = C(w, h)
    rx, ry = 9.6 + squash * 2.2, 7.6 - squash * 2.0
    floor = base - lift
    cy = floor - ry + 0.6
    ellipse(c, 12.5, cy, rx, ry, 'g', ymax=floor)
    for x in range(w):
        for y in (floor, floor - 1):
            if c.g[y][x] == 'g': c.g[y][x] = 'd'
    top = round(cy - ry)
    for x, y in ((6, top + 3), (7, top + 2), (8, top + 2), (6, top + 4)): c.px(x, y, 'l')
    # crown
    crown = top - 1
    for x in range(9, 17): c.px(x, crown, 'y'); c.px(x, crown + 1, 'y')
    for x in (9, 12, 13, 16): c.px(x, crown - 1, 'y')
    for x in (9, 16): c.px(x, crown - 2, 'y')
    c.px(12, crown - 2, 'y'); c.px(13, crown - 2, 'y')
    c.px(12, crown, 'r'); c.px(13, crown, 'r')
    # angry eyes: white, pupil looking right, slanted brow
    eye = round(cy - 0.6)
    if face == 'x':
        for x0 in (12, 17):
            for i in range(3): c.px(x0 + i, eye, 'e')
    else:
        for x0 in (12, 17):
            for dx in range(3):
                for dy in range(2): c.px(x0 + dx, eye + dy, 'w')
            c.px(x0 + 2, eye, 'e'); c.px(x0 + 2, eye + 1, 'e')
        for i in range(3): c.px(11 + i, eye - 3 + i, 'e')        # left brow slanted down
        for i in range(3): c.px(18 + i, eye - 2 - (i > 0), 'e')
    for x in range(13, 18): c.px(x, eye + 5, 'e')                 # mouth
    c.px(13, eye + 4, 'e'); c.px(17, eye + 4, 'e')
    return outline(c).rows()

BOSS = dict(move=[boss(0.8), boss(0.0), boss(-0.6, lift=3), boss(0.0, lift=1)], hit=[boss(1.2, face='x')])


# --- Skeleton: walks ---------------------------------------------------------
SKELETON_P = {'k': (0.16, 0.14, 0.18), 'w': (0.95, 0.93, 0.86), 's': (0.74, 0.72, 0.66), 'e': (0.12, 0.10, 0.14), 'r': (0.86, 0.26, 0.26)}

SKULL = [
    "..wwwww.",
    ".wwwwwww",
    ".wwewwew",
    ".wwewwew",
    ".wwwwwww",
    "..wswsw.",
]

def skeleton(step=0, arms=0, face='n', w=13, h=18):
    c = C(w, h)
    bob = 1 if step == 0 else 0
    skull = [r for r in SKULL]
    if face == 'x':
        skull = [r.replace('e', 'r') for r in skull]
    c.put(skull, 2, 1 + bob)
    c.px(6, 7 + bob, 's')                                   # boyun
    for x in range(4, 9): c.px(x, 8 + bob, 'w')             # omuz
    for y in (9, 10, 11):                                   # kaburga
        for x in (5, 6, 7): c.px(x, y + bob, 'w' if (y + x) % 2 else 's')
    c.px(6, 12 + bob, 's')
    for x in (5, 6, 7): c.px(x, 13, 'w')                    # pelvis
    # arms: swing while walking, raised on a hit
    if face == 'x':
        for i in range(3): c.px(3 - (i > 1), 7 + bob - i, 'w'); c.px(9 + (i > 1), 7 + bob - i, 'w')
    else:
        for i in range(3):
            c.px(3 - (arms > 0 and i == 2), 9 + bob + i, 'w')
            c.px(9 + (arms < 0 and i == 2) + (arms > 0 and i > 0), 9 + bob + i - (arms > 0), 'w')
    # bacaklar
    if step == 0:
        for y in (14, 15): c.px(5, y, 'w'); c.px(7, y, 'w')
        c.px(5, 16, 'w'); c.px(6, 16, 'w'); c.px(7, 16, 'w'); c.px(8, 16, 'w')
    else:
        front, back = (8, 4) if step > 0 else (7, 5)
        c.px(7, 14, 'w'); c.px(front, 15, 'w'); c.px(front, 16, 'w'); c.px(front + 1, 16, 'w')
        c.px(5, 14, 'w'); c.px(back, 15, 'w'); c.px(back, 16, 'w'); c.px(back + 1, 16, 'w')
    return outline(c).rows()

SKELETON = dict(move=[skeleton(1, 1), skeleton(0, 0), skeleton(-1, -1), skeleton(0, 0)], hit=[skeleton(0, 0, face='x')])


# --- Bat: flies -----------------------------------------------------------
BAT_P = {'k': (0.10, 0.07, 0.14), 'b': (0.36, 0.26, 0.48), 'm': (0.52, 0.38, 0.66), 'y': (0.99, 0.82, 0.25), 'w': (1, 1, 1), 'p': (0.92, 0.55, 0.66)}

BAT_UP = [
    "mm...........mm.",
    "mmm.........mmm.",
    ".mmmm.b.b.mmmm..",
    "..mmmmbbbmmmm...",
    "...mmbybybmm....",
    ".....bbwbb......",
    "......bbb.......",
]
BAT_MID = [
    "................",
    "......b.b.......",
    "mmmmmmbbbmmmmmm.",
    ".mmmmbybybmmmm..",
    "..m.mbbwbbm.m...",
    "......bbb.......",
    "................",
]
BAT_DOWN = [
    "................",
    "......b.b.......",
    "....mmbbbmm.....",
    "...mmbybybmm....",
    "..mmmbbwbbmmm...",
    ".mmm..bbb..mmm..",
    ".mm.........mm..",
]
BAT_HIT = [
    "................",
    "......b.b.......",
    ".mm..mbbbm..mm..",
    "..mmmbwbwbmmm...",
    "...mmbbpbbmm....",
    "......bbb.......",
    "................",
]
BAT = dict(move=[drawn(g, 17, 9) for g in (BAT_UP, BAT_MID, BAT_DOWN, BAT_MID)], hit=[drawn(BAT_HIT, 17, 9)])


# --- Shade: glides, hides -----------------------------------------------
SHADE_P = {'k': (0.05, 0.05, 0.10), 's': (0.20, 0.20, 0.34), 'n': (0.30, 0.30, 0.48), 'c': (0.45, 0.95, 0.98), 'w': (1, 1, 1)}

def shade(wave=0, face='n', w=14, h=16):
    c = C(w, h)
    ellipse(c, 6.5, 5.5, 4.6, 4.6, 's')
    for y in range(6, 11):
        for x in range(2 + (y - 6) // 2, 12 - (y - 6) // 3): c.px(x, y, 's')
    # tail: waves toward the left
    tail = [(5, 11), (6, 11), (7, 11), (8, 11), (4 + wave, 12), (5 + wave, 12), (6 + wave, 12), (3 + wave * 2, 13), (4 + wave * 2, 13), (2 + wave * 2, 14)]
    for x, y in tail: c.px(x, y, 's')
    for x, y in ((4, 2), (5, 2), (3, 3), (3, 4)): c.px(x, y, 'n')   # glow of the hood
    if face == 'x':
        for x in (6, 7, 9, 10): c.px(x, 6, 'w')
    else:
        for x in (7, 10): c.px(x, 5, 'c'); c.px(x, 6, 'c')
    return outline(c).rows()

SHADE = dict(move=[shade(0), shade(1), shade(0), shade(-1)], hit=[shade(1, face='x')])


# --- Bug: crawls ---------------------------------------------------------
BUG_P = {'k': (0.10, 0.08, 0.10), 'h': (0.86, 0.30, 0.26), 'd': (0.20, 0.14, 0.16), 'f': (0.26, 0.20, 0.22), 'w': (1, 1, 1), 'l': (0.98, 0.62, 0.56)}

def bug(step=0, face='n', w=15, h=10):
    c = C(w, h)
    ellipse(c, 6.0, 5.2, 4.8, 3.4, 'h', ymax=6)
    for x, y in ((4, 3), (7, 5), (5, 6), (8, 3)): c.px(x, y, 'd')    # benekler
    c.px(4, 2, 'l'); c.px(5, 2, 'l')
    for x in (10, 11):
        for y in (4, 5, 6): c.px(x, y, 'f')                           # head
    c.px(11, 5, 'w') if face != 'x' else c.px(11, 4, 'w')
    c.px(12, 2, 'f'); c.px(11, 3, 'f')                                # anten
    legs = {0: ((3, 0), (6, 0), (9, 0)), 1: ((2, 0), (6, 1), (9, 0)), -1: ((3, 1), (5, 0), (10, 0))}[step]
    for x, dy in legs:
        c.px(x, 7, 'f')
        if not dy: c.px(x, 8, 'f')
    if face == 'x':
        for x in (2, 6, 10): c.px(x, 8, 'f')
    return outline(c).rows()

BUG = dict(move=[bug(1), bug(0), bug(-1), bug(0)], hit=[bug(0, face='x')])


ENEMIES = [
    ('Slime', SLIME_P, SLIME), ('Skeleton', SKELETON_P, SKELETON), ('Bat', BAT_P, BAT),
    ('Shade', SHADE_P, SHADE), ('Bug', BUG_P, BUG), ('Boss', BOSS_P, BOSS),
]


if __name__ == '__main__':
    # Preview: each enemy's frames large, with the pets side by side below at the same scale.
    import os, sys
    from PIL import Image, ImageDraw, ImageFont
    sys.path.insert(0, os.path.dirname(__file__))
    import cat, bunny, penguin

    def sprite(grid, palette, scale):
        w, h = max(len(r) for r in grid), len(grid)
        img = Image.new('RGBA', (w * scale, h * scale), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        for y, row in enumerate(grid):
            for x, ch in enumerate(row):
                if ch in palette:
                    d.rectangle([x * scale, y * scale, (x + 1) * scale - 1, (y + 1) * scale - 1],
                                fill=tuple(int(v * 255) for v in palette[ch]) + (255,))
        return img

    try:
        font = ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc', 22)
        small = ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc', 16)
    except Exception:
        font = small = ImageFont.load_default()

    big, cell_w, row_h, label_w = 7, 200, 205, 120
    width = label_w + 5 * cell_w + 20
    height = 40 + len(ENEMIES) * row_h + 260
    sheet = Image.new('RGBA', (width, height), (58, 60, 68, 255))
    d = ImageDraw.Draw(sheet)
    for i, title in enumerate(['move 1', 'move 2', 'move 3', 'move 4', 'hit']):
        d.text((label_w + i * cell_w + 50, 10), title, fill=(170, 172, 180), font=small)
    for r, (name, palette, anim) in enumerate(ENEMIES):
        top = 40 + r * row_h
        d.text((14, top + row_h // 2 - 12), name, fill=(240, 240, 244), font=font)
        d.line([(label_w, top + row_h - 12), (width - 20, top + row_h - 12)], fill=(96, 98, 108), width=2)
        for i, grid in enumerate(anim['move'] + anim['hit']):
            img = sprite(grid, palette, big)
            sheet.alpha_composite(img, (label_w + i * cell_w + (cell_w - img.width) // 2, top + row_h - 12 - img.height))

    # At the same scale (3× as on screen) next to the pets: on light and dark backgrounds.
    top = 40 + len(ENEMIES) * row_h + 10
    d.text((14, top), 'At on-screen size, next to the pets', fill=(240, 240, 244), font=font)
    for band, color in enumerate([(232, 232, 236, 255), (30, 32, 40, 255)]):
        y0 = top + 40 + band * 100
        d.rectangle([14, y0, width - 14, y0 + 90], fill=color)
        ground = y0 + 80
        x = 34
        actors = [(cat.A['sit'][0], cat.P), (bunny.A['sit'][0], bunny.P), (penguin.A['idle'][0], penguin.P)]
        actors += [(anim['move'][1], palette) for _, palette, anim in ENEMIES]
        for grid, palette in actors:
            img = sprite(grid, palette, 3)
            sheet.alpha_composite(img, (x, ground - img.height))
            x += img.width + 34
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'enemies.png')
    sheet.convert('RGB').save(out)
    print(out)
