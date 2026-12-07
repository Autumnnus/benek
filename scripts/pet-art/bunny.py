from lib import *
P = {'k': (0.22,0.16,0.14), 'o': (0.80,0.67,0.53), 'd': (0.62,0.49,0.37), 'p': (0.95,0.62,0.68), 'w': (0.98,0.96,0.93), 'e': (0.1,0.07,0.07)}
W, H = 16, 14
SIT = [
 "........kk.kk...",
 ".......kpkkpk...",
 ".......kpkkpk...",
 ".......kpkkpk...",
 "........kokok...",
 "......kkooooko..",
 "....kkoooooekok.",
 "...koooooooooook",
 "..koooooodooopk.",
 ".kkooooooodwwk..",
 "kwwkoooooodwwk..",
 "kwwkoooooodkk...",
 ".kkdoooooodkwk..",
 "..kkkkkkkkkkkk..",
]
def fix(g):
    g = [r.ljust(W, '.')[:W] for r in g]
    return g
SIT = fix(SIT)
def edit(g, changes):
    g = [list(r) for r in g]
    for (x, y), ch in changes.items(): g[y][x] = ch
    return [''.join(r) for r in g]
def shift(g, dy):
    blank = '.' * W
    return ([blank] * dy + g[:H - dy]) if dy >= 0 else (g[-dy:] + [blank] * (-dy))
blink = edit(SIT, {(11, 6): 'k', (10, 6): 'k'})
blink = edit(SIT, {(11, 6): 'o', (10, 6): 'k', (12, 6): 'k'})
happy = edit(blink, {(12, 8): 'p'})
twitch = edit(SIT, {(11, 0): '.', (12, 0): '.', (10, 1): 'k', (11, 1): 'k', (12, 1): 'k', (10, 2): 'k', (11, 2): 'p', (12, 2): 'k'})
twitch = edit(SIT, {(11, 0): '.', (12, 0): '.', (12, 1): 'k', (12, 1): '.', (13, 1): '.', (11, 1): 'k', (12, 2): 'k', (13, 2): 'k'})
wide = edit(SIT, {(11, 6): 'w', (12, 6): 'e'})
# ears laid back (crouching / lying)
def ears_back(g):
    g = [list(r) for r in g]
    for y in range(0, 5):
        for x in range(6, 14): g[y][x] = '.'
    for (x, y), ch in {(4,2):'k',(5,2):'k',(6,2):'k',(3,3):'k',(4,3):'p',(5,3):'p',(6,3):'p',(7,3):'k',(4,4):'k',(5,4):'k',(6,4):'k',(7,4):'k',(8,4):'k',(9,4):'k',(10,4):'k'}.items():
        g[y][x] = ch
    return [''.join(r) for r in g]
crouch = shift(ears_back(SIT), 1)
AIR = fix([
 "................",
 "....kkk.........",
 "...kpppkkk......",
 "....kkkkkkkk....",
 "......kooooook..",
 "..kkkooooooekok.",
 ".koooooooooooook",
 "kwwkooooodoooopk",
 "kwwkoooooodookk.",
 ".kkooooooodkk...",
 "kkkkkkddkkokk...",
 "kooook..kok.....",
 ".kkkk...kk......",
 "................",
])
LAND = fix([
 "................",
 ".........kk.kk..",
 "........kpkkpk..",
 "........kpkkpk..",
 "........kpkpk...",
 "...kkkkkkooookk.",
 ".kkooooooooekok.",
 "kwwkoooooooooook",
 "kwwkooooodooopk.",
 ".kkoooooodwwkk..",
 "..kkooooodkok...",
 "....kkkkkkkok...",
 "..........kok...",
 "..........kkk...",
])
LIE = fix([
 "................",
 "................",
 "................",
 "................",
 "................",
 "................",
 "..........kkkk..",
 "......kkkkpppk..",
 "...kkkoooookkkk.",
 ".kkooooooooekok.",
 "kwwkoooooooooook",
 "kwwkoooooooooopk",
 ".kkdddooooookkk.",
 "..kkkkkkkkkkkk..",
])
sleep = edit(LIE, {(11, 9): 'k', (12, 9): 'o', (10, 9): 'k'})
lieblink = sleep
DANGLE = fix([
 "......kk.kk.....",
 ".....kpkkpk.....",
 ".....kpkkpk.....",
 "......kokok.....",
 ".....kooooook...",
 "....kooowoeok...",
 "....koooooook...",
 ".....kooopok....",
 "....koooooook...",
 "...kokoooookok..",
 "...kokoooookok..",
 "....koooooook...",
 "....kwk...kok...",
 ".....k.....kk...",
])
groom1 = edit(blink, {(13, 9): 'k', (12, 9): 'o', (12, 10): 'k', (13, 8): 'k'})
groom2 = shift(groom1, 1)
A = dict(
 idle=[SIT, SIT, SIT, twitch, SIT, blink, SIT, SIT],
 sit=[SIT, SIT, blink, SIT, twitch, SIT],
 walk=[crouch, AIR, AIR, LAND, SIT],
 run=[crouch, AIR, LAND],
 jump=[AIR], fall=[AIR], land=[crouch],
 lie=[LIE, LIE, LIE, lieblink],
 sleep=[sleep],
 groom=[groom1, groom2, groom1, blink],
 love=[happy, happy, shift(happy, 1), happy],
 scared=[shift(wide, -1), wide],
 dance=[happy, AIR, twitch, crouch],
 dragged=[DANGLE],
)
if __name__ == '__main__':
    import sys
    keys = sys.argv[1].split(',') if len(sys.argv) > 1 else list(A)
    png('bunny.png', [A[k] for k in keys], P, scale=8)
