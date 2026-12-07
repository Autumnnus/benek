from quad import *
P = {'k': (0.16,0.12,0.12), 'o': (0.95,0.62,0.27), 'd': (0.80,0.46,0.17), 'w': (1,0.95,0.88), 'p': (0.95,0.52,0.6), 'g': (0.36,0.75,0.42)}
heads = {
 'n': [".k...k.", "kok.kok", "koooook", "kgoogok", "koowwpk", ".kwwwk.", "..kkk.."],
 'b': [".k...k.", "kok.kok", "koooook", "kkookok", "koowwpk", ".kwwwk.", "..kkk.."],
 's': [".k...k.", "kok.kok", "koooook", "kkookkk", "koowwpk", ".kwwwk.", "..kkk.."],
 'h': [".k...k.", "kok.kok", "koooook", "kkookok", "koowwpk", ".kpwwk.", "..kkk.."],
 'w': ["k.....k", "kok.kok", "koooook", "kwoowok", "koowwpk", ".kwkwk.", "..kkk.."],
 'l': [".k...k.", "kok.kok", "koooook", "kkookok", "koowwpk", ".kwwppk", "..kkkpk"],
}
torso = [
 ".kkkkkkkkk..",
 "koodoodoook.",
 "kooodoodoook",
 "koooooooooook",
 "koooooooooook",
 ".kkoooooookk.",
]
def tail(c, y, sway, kind):
    if kind == 'p':   # fluffy, upright
        for i in range(6):
            c.px(1, y + i, 'k'); c.px(2, y + i, 'o'); c.px(3, y + i, 'o'); c.px(4, y + i, 'k')
        c.px(2, y - 1, 'k'); c.px(3, y - 1, 'k')
        return
    if kind == 'u':
        pts = [(0, 2), (1, 3), (2, 4)]
    else:
        pts = {-1: [(1,0),(1,1),(1,2),(1,3),(2,4)], 0: [(2,0),(1,1),(1,2),(1,3),(2,4)], 1: [(3,0),(2,1),(1,2),(1,3),(2,4)]}[sway]
    for x, yy in pts:
        c.px(x - 1, y + 1 + yy, 'k'); c.px(x + 1, y + 1 + yy, 'k'); c.px(x, y + 1 + yy, 'o')
    x0, y0 = pts[0]; c.px(x0, y + y0, 'k')
def sit(sway):
    c = C(18, 14)
    body = [
     ".........koooook.",
     "......kkkkooowok.",
     ".....koodoooowwk.",
     "....koodooooowwk.",
     "...kooodoooooook.",
     "..koooodoookokok.",
     "..kooooooookokok.",
     "..kkkkkkkkkkkkkk.",
    ]
    for r in body: assert len(r) == 17, (r, len(r))
    c.put(body, 0, 6)
    t = {0: ["kkkk.", "oook.", "kkk.."], 1: [".kkk.", "kook.", "kkk.."], -1: ["kkkkk", "ooook", "kkkk."]}[sway]
    c.put(t, 0, 11)
    return c.rows()
def lie(sway):
    c = C(18, 14)
    c.put([
     "..kkkkkkkk.....",
     ".koodoodook....",
     "koooodoodoook..",
     "kooooooooooookk",
     ".kkkkkkkkkkkkk.",
    ], 1, 9)
    c.put(["kkkk", "kooo", "kkkk"], 14, 11)
    t = {0: ["kk..", "ok..", "ok..", "kk.."], 1: [".k..", "kok.", "kok.", "kk.."], -1: ["k...", "ok..", "ok..", "kk.."]}[sway]
    c.put(t, 0, 10)
    return c.rows()
def dangle(phase):
    c = C(18, 14)
    c.put([".k...k.", "kok.kok", "koooook", "kgoogok", "koowwpk", ".kwwwk."], 6, 0)
    c.put(["..kkkk..", ".kooook.", "koodook.", "kooooook", "kooooook", ".kooook.", ".kok.kok", ".kok.kok", ".kk..kk."], 5, 6)
    c.put(["k", "ok", "ok"] if phase else [".k", ".ok", "..ok"], 6, 11)
    return c.rows()
cat = Quad(18, 14, heads, (11, 1), torso, (2, 5), (3, 5, 10, 12), tail, sit, (9, 0), lie, (10, 6), dangle)
A = cat.actions()
if __name__ == '__main__':
    import sys
    keys = sys.argv[1].split(',') if len(sys.argv) > 1 else list(A)
    png('cat.png', [A[k] for k in keys], P, scale=8)
