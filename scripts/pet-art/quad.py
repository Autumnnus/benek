from lib import *

class Quad:
    """Four-legged animal: builds frames from head + body + tail + four leg parts."""
    def __init__(s, W, H, heads, head_at, torso, torso_at, legs, tail, sit, sit_head_at, lie, lie_head_at, dangle, fur='o', shade='d'):
        s.W, s.H = W, H; s.heads, s.head_at, s.torso, s.torso_at = heads, head_at, torso, torso_at
        s.legs, s.tail, s.sit, s.sit_head_at, s.lie, s.lie_head_at, s.dangle = legs, tail, sit, sit_head_at, lie, lie_head_at, dangle
        s.fur, s.shade = fur, shade
        s.ground = H - 1

    def leg(s, c, x, top, phase, shade, ground=None):
        ground = s.ground if ground is None else ground
        n = ground - top
        for i in range(n):
            sx = x + round(phase * i / max(n - 1, 1))
            c.px(sx, top + i, 'k'); c.px(sx + 1, top + i, shade); c.px(sx + 2, top + i, 'k')
        fx = x + phase
        for d in range(3): c.px(fx + d, ground, 'k')

    def stand(s, phases=(0, 0, 0, 0), bob=0, sway=0, face='n', lift=0, tail='n'):
        """lift: in the air (legs do not touch the ground)."""
        c = C(s.W, s.H)
        base = bob - lift
        tx, ty = s.torso_at
        top = ty + base + len(s.torso) - 1
        ground = s.ground - lift
        bx1, bx2, fx1, fx2 = s.legs
        s.leg(c, bx1, top, phases[0], s.shade, ground); s.leg(c, fx1, top, phases[2], s.shade, ground)
        s.tail(c, base, sway, tail)
        c.put(s.torso, tx, ty + base)
        s.leg(c, bx2, top, phases[1], s.fur, ground); s.leg(c, fx2, top, phases[3], s.fur, ground)
        hx, hy = s.head_at
        c.put(s.heads[face], hx, hy + base)
        return c.rows()

    def sitting(s, face='n', sway=0, paw=False, dy=0):
        c = C(s.W, s.H)
        c.put(s.sit(sway), 0, 0)
        hx, hy = s.sit_head_at
        c.put(s.heads[face], hx, hy + dy)
        if paw: c.put(paw if isinstance(paw, list) else [], 0, 0)
        return c.rows()

    def lying(s, face='n', sway=0, dy=0):
        c = C(s.W, s.H)
        c.put(s.lie(sway), 0, 0)
        hx, hy = s.lie_head_at
        c.put(s.heads[face], hx, hy + dy)
        return c.rows()

    def actions(s):
        st = s.stand
        walk = [st((-2, 2, 2, -2), 0, -1), st((-1, 1, 1, -1), 0, 0), st((0, 0, 0, 0), -1, 0),
                st((2, -2, -2, 2), 0, 1), st((1, -1, -1, 1), 0, 0), st((0, 0, 0, 0), -1, 0)]
        run = [st((2, 3, -2, -1), -1, 1), st((-3, -2, 3, 2), -2, -1, lift=0), st((-1, 0, 1, 2), -1, 0), st((1, 2, -1, -2), 0, 1)]
        idle = [st(), st(), st(sway=1), st(sway=1), st(sway=1, face='b'), st(), st(), st(sway=-1)]
        sit = [s.sitting(), s.sitting(), s.sitting(sway=1), s.sitting(sway=1), s.sitting(face='b'), s.sitting(), s.sitting(sway=-1), s.sitting(sway=-1)]
        lie = [s.lying(), s.lying(), s.lying(sway=1), s.lying(face='b'), s.lying(), s.lying(face='s', dy=1)]
        sleep = [s.lying(face='s', dy=1), s.lying(face='s', dy=1), s.lying(face='s', dy=1, sway=1), s.lying(face='s', dy=1, sway=1)]
        jump = [st((-3, -2, 3, 2), -2, -1, tail='u')]
        fall = [st((-1, 0, 1, 0), -1, 1, face='w', tail='u')]
        land = [st((-1, 1, 1, -1), 1, 0)]
        scared = [st((-2, -1, 2, 1), -1, 0, face='w', tail='p'), st((-2, -1, 2, 1), -2, 0, face='w', tail='p')]
        love = [s.sitting(face='h'), s.sitting(face='h', sway=1), s.sitting(face='h', dy=1), s.sitting(face='h', sway=-1)]
        dance = [st((0, 0, 0, 0), -1, -1, face='h'), st((-2, -1, 2, 1), -2, 0, face='h', tail='u'), st((0, 0, 0, 0), -1, 1, face='h'), st((1, 2, -1, -2), 0, 0, face='h')]
        groom = [s.sitting(face='b', dy=1), s.sitting(face='l', dy=1), s.sitting(face='b', dy=1), s.sitting(face='l', dy=1)]
        dragged = [s.dangle(0), s.dangle(1)]
        return dict(walk=walk, run=run, idle=idle, sit=sit, lie=lie, sleep=sleep, jump=jump, fall=fall, land=land,
                    scared=scared, love=love, dance=dance, groom=groom, dragged=dragged)
