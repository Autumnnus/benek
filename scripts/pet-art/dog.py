from quad import *

P = {'k': (0.15,0.11,0.09), 'o': (0.86,0.66,0.42), 'd': (0.58,0.37,0.2), 'w': (0.99,0.95,0.87), 'p': (0.93,0.45,0.5), 'g': (0.15,0.11,0.09)}
heads = {
 'n': ["..kkkk...", ".kdooook.", "kddokoook", "kddoowwwk", "kddooowk.", ".kkoook..", "...kkk..."],
 'b': ["..kkkk...", ".kdooook.", "kddoooook", "kddkkwwwk", "kddooowk.", ".kkoook..", "...kkk..."],
 's': ["..kkkk...", ".kdooook.", "kddoooook", "kddkkwwwk", "kddooowk.", ".kkoook..", "...kkk..."],
 'h': ["..kkkk...", ".kdooook.", "kddkooook", "kddoowwwk", "kddoookk.", ".kkooppk.", "...kkpk.."],
 'w': ["..kkkk...", ".kdooook.", "kddkkooook"[:9], "kddkkwwwk", "kddooowk.", ".kkoook..", "...kkk..."],
 'l': ["..kkkk...", ".kdooook.", "kddkooook", "kddoowwwk", "kddoookk.", ".kkooopk.", "...kkkpk."],
}
heads['w'] = ["..kkkk...", ".kdooook.", "kddwkoook", "kddoowwwk", "kddoookk.", ".kkook...", "...kk...."]
torso = [
 ".kkkkkkkkk...",
 "kooddddoook..",
 "kodddddooook.",
 "kooooooooooook",
 "koowwwwwwooook",
 ".kkwwwwwwwkk..",
]
def tail(c, y, sway, kind):
    # short, perked up; wags
    pts = {'u': [(1, 2), (0, 1)], 'p': [(2, 1), (2, 0), (2, -1)]}.get(kind)
    if pts is None:
        pts = {-1: [(2, 3), (1, 2), (0, 1)], 0: [(2, 3), (2, 2), (1, 1)], 1: [(2, 3), (3, 2), (3, 1)]}[sway]
    for x, yy in pts:
        c.px(x - 1, y + 3 + yy, 'k'); c.px(x + 1, y + 3 + yy, 'k'); c.px(x, y + 3 + yy, 'o')
    x0, y0 = pts[-1]; c.px(x0, y + 2 + y0, 'k')
def sit(sway):
    c = C(19, 14)
    body = [
     "........koooook..",
     "......kkkoowwwk..",
     ".....koddoowwwk..",
     "....koddddowwwk..",
     "...kooddoooowwk..",
     "..kooooooookokok.",
     "..kooooooookokok.",
     "..kkkkkkkkkkkkkk.",
    ]
    c.put(body, 0, 6)
    t = {0: ["..k.", ".kok", "..kk"], 1: [".k..", "kok.", "kk.."], -1: ["...k", "..ko", "..kk"]}[sway]
    c.put(t, 0, 10)
    return c.rows()
def lie(sway):
    c = C(19, 14)
    c.put([
     "..kkkkkkkk.....",
     ".kooddddok.....",
     "kooddddooook...",
     "kooooooooooookk",
     ".kkkkkkkkkkkkk.",
    ], 1, 9)
    c.put(["kkkk", "kwww", "kkkk"], 14, 11)
    c.put({0: ["k.", "ok", "kk"], 1: [".k", "ko", "kk"], -1: ["kk", "ok", "kk"]}[sway], 0, 9)
    return c.rows()
def dangle(phase):
    c = C(19, 14)
    c.put(heads['w'], 6, 0)
    c.put(["..kkkk..", ".kooook.", "koddook.", "koddoook", "kowwwwok", ".kwwwwk.", ".kok.kok", ".kok.kok", ".kk..kk."], 5, 6)
    c.put(["k", "ok", "ok"] if phase else [".k", ".ok", "..ok"], 5, 11)
    return c.rows()
dog = Quad(19, 14, heads, (10, 1), torso, (2, 5), (3, 5, 10, 12), tail, sit, (8, 0), lie, (10, 6), dangle)
A = dog.actions()
if __name__ == '__main__':
    import sys
    keys = sys.argv[1].split(',') if len(sys.argv) > 1 else list(A)
    png('dog.png', [A[k] for k in keys], P, scale=8)
