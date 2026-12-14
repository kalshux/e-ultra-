#!/usr/bin/env python3
"""Cepro: a little helper who lives on your desktop and runs e for you.

Click him and tell him what to do in plain English.
Right-click him for options. Drag him to move him, or drag him off the screen to send him away.
"""
import math
import os
import random
import re
import shutil
import signal
import subprocess
import sys
import threading
import time

W, H = 400, 560          # window size
SX, SY = 120, H - 312    # where his 160x300 figure starts
BUBBLE = (8, 8, W - 16)  # x, y, width of the speech bubble

DATA = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "e-ultra", "cepro")
if os.name == "nt":
    DATA = os.path.join(os.environ.get("APPDATA", os.path.expanduser("~")), "e-ultra", "cepro")
CONF = os.path.join(DATA, "talk")
PIDF = os.path.join(DATA, "pid")

# ── colors ────────────────────────────────────────────────────────────────
C = {
    "white": "#eef1fb", "white2": "#cdd3ee",
    "blue": "#4a5ee8", "blue2": "#5f7cf0", "blue3": "#3b4fd0",
    "pur": "#3b2a8c", "pur2": "#2a1a5e", "vio": "#6a4fd8", "vio2": "#5a3fc0",
    "teal": "#3fb7c9", "teal2": "#2f98aa", "dark": "#141a3a",
    "ball": "#f08a24", "ball2": "#c96a12", "glow": "#9fd8ff",
    "bub": "#f7f5ff", "bubline": "#6a4fd8", "text": "#1d1748", "dim": "#6b6790",
    "btn": "#6a4fd8", "btn2": "#d9d4ff",
}

# ── what he says ─────────────────────────────────────────────────────────
LINES = {
    "hello": ["Hi! I'm Cepro. Click me and tell me what to do.",
              "Hey you. I live here now. Click me if you need anything.",
              "Cepro online. Systems sparkly. Let's go.",
              "Oh, a new desktop! It's roomy. I like it.",
              "Hello hello! I'm small, but I can run your whole computer."],
    "idle": ["La la la... just guarding your desktop.",
             "Your files are very quiet today.",
             "I counted your pixels. There are a lot.",
             "Do you think the cursor gets lonely?",
             "I'm not bored. I'm buffering.",
             "Fun fact: I'm made of triangles. Very sharp ones.",
             "If you need me, I'm right here. Being shiny.",
             "Hmm... should I reorganize your icons? Kidding.",
             "My hair took four hundred polygons, thank you.",
             "Click me. Or don't. I'm cool either way.",
             "I wonder what the terminal dreams about.",
             "Tip: you can ask me things like 'how much ram do I have'.",
             "Tip: try 'install vlc' or 'turn on dark mode'.",
             "Tip: drag me anywhere you like."],
    "ball": ["Watch this.", "Dribble, dribble...", "Three points. Easy.",
             "Nothing but net. Well, nothing but desktop.",
             "Don't tell anyone, but this ball is fake.",
             "I never miss. I'm a computer."],
    "spin": ["Look, no hands! Well, one hand.", "Spinning at exactly 60 frames per second.",
             "Ta-da!"],
    "wave": ["Hi!", "Hello there!", "Hey! Over here!", "*waves*", "Yoo-hoo!"],
    "dance": ["Dance break!", "This is my favorite song. It's silent.", "Beep boop, boop beep."],
    "look": ["Hm? Did something move?", "I'm watching your windows. Kindly.", "All clear."],
    "sleep": ["Zzz... five more minutes...", "Zzz... dreaming in binary...", "Mm... sleep mode..."],
    "wake": ["I'm awake! I was just resting my eyes.", "Huh? Oh! Hi!", "Back online!"],
    "ask": ["What should I do?", "Tell me what you need.", "Yes? I'm listening.",
            "Go ahead, plain English is fine.", "What can I do for you?"],
    "think": ["Let me think...", "Checking...", "One sec...", "Hmm..."],
    "confirm": ["Here's what I'll do. Okay?", "This is the plan. Should I?",
                "Ready when you are.", "Want me to go ahead?"],
    "done": ["Done!", "All finished.", "Easy. What's next?", "Did it!", "There you go.",
             "Mission complete."],
    "fail": ["Oops. That didn't work.", "Hmm, that went wrong. Sorry!",
             "Something got in the way.", "That didn't go how I planned."],
    "confused": ["I'm not sure what you mean. Try saying it another way?",
                 "Hmm, I don't know that one yet.", "Could you say it differently?",
                 "That one's a mystery to me."],
    "cancel": ["Okay, never mind.", "No problem. Nothing changed.", "Cancelled!"],
    "terminal": ["This one needs your password, so I opened a terminal.",
                 "I opened a terminal for this one. It needs you."],
    "poke": ["Hey! That tickles.", "Yes, yes, I'm real.", "Ow. My polygons.",
             "You found my click spot!", "Boop."],
    "drag": ["Wheee!", "Where are we going?", "Moving day!"],
    "teleport": ["Be right back!", "Zip!", "Teleporting!", "Change of scenery.", "Whoosh!",
                 "This spot looks better."],
    "vanish": ["Poof! Say 'e hello cepro' when you want me back.", "Okay, I'm out. See you next login!",
               "Bye bye! I'll be back next time you log in."],
    "bye": ["Bye! Say 'e hello cepro' if you miss me.", "See you later!"],
    "mute": ["Okay, I'll be quiet.", "Shh. Silent mode."],
    "unmute": ["Yay, I can talk again!"],
}


def line(kind):
    return random.choice(LINES[kind])


# ── geometry ──────────────────────────────────────────────────────────────
def rot(pts, px, py, a):
    ca, sa = math.cos(a), math.sin(a)
    return [(px + (x - px) * ca - (y - py) * sa, py + (x - px) * sa + (y - py) * ca) for x, y in pts]


def mirror(pts):
    return [(160 - x, y) for x, y in pts]


# ── how he looks: 2D cartoon, galaxy hair, glitchy echo ─────────────────
INK = "#1a1446"
K = {"suit": "#3d5cf0", "suit2": "#2c3fc4", "pur": "#7a3fe0", "pur2": "#5a2fb8", "skin": "#eaf3ff",
     "hair": "#7b3fe4", "hair2": "#3f5cf0", "eye": "#5fe8ff", "echo": "#8fd0ff", "echo2": "#c9b6ff",
     "white": "#ffffff"}

# joints, in his 160x300 space
SH_L, EL_L, WR_L = (60, 104), (50, 144), (46, 182)
SH_R, EL_R, WR_R = (100, 104), (110, 144), (114, 182)
HIP_L, KNEE_L, ANK_L = (72, 178), (63, 231), (57, 281)
HIP_R, KNEE_R, ANK_R = (88, 178), (99, 229), (106, 279)
NECKP = (80, 96)
SHOULDER_R, HAND_R = SH_R, (115, 192)


def smooth(pts, n=4):
    """A soft closed curve through the points."""
    out, m = [], len(pts)
    for i in range(m):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[(i + 1) % m], pts[(i + 2) % m]
        for k in range(n):
            t = k / n
            out.append(tuple(0.5 * (2 * p1[j] + (p2[j] - p0[j]) * t
                                    + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                                    + (3 * p1[j] - p0[j] - 3 * p2[j] + p3[j]) * t ** 3) for j in (0, 1)))
    return out


def limb(joints, widths):
    """A tapered limb along a chain of joints."""
    left, right = [], []
    for i, (x, y) in enumerate(joints):
        a, b = joints[max(i - 1, 0)], joints[min(i + 1, len(joints) - 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        d = math.hypot(dx, dy) or 1
        nx, ny, w = -dy / d, dx / d, widths[i] / 2
        left.append((x + nx * w, y + ny * w))
        right.append((x - nx * w, y - ny * w))
    return left + right[::-1]


def claw(wx, wy, ang):
    """A spiky cartoon hand at the wrist, pointing along ang."""
    dx, dy = math.cos(ang), math.sin(ang)

    def at(f, s):
        return (wx + dx * f - dy * s, wy + dy * f + dx * s)
    return [at(-1, -3.5), at(6, -5.5), at(9, -9), at(9, -4), at(15, -3), at(10, -1), at(16, 1.5),
            at(10, 2.5), at(13, 6), at(7, 4.5), at(-1, 3.5)]


def arm(sh, el, wr, a, bend):
    e = rot([el], *sh, a)[0]
    w = rot([rot([wr], *el, bend)[0]], *sh, a)[0]
    ang = math.atan2(w[1] - e[1], w[0] - e[0])
    return sh, e, w, ang


def hair_shape(t, scale, cx=80, cy=54, ph=0.0):
    """Big wild galaxy hair: soft lobes with a few sharp points, moving a little."""
    pts = []
    n = 40
    spikes = {3: 1.0, 9: 0.8, 14: 1.1, 20: 0.7, 27: 1.0, 33: 0.9, 37: 0.8}
    for i in range(n):
        th = -math.pi / 2 + 2 * math.pi * i / n
        r = (52 + 11 * math.sin(3 * th + 1 + ph + 0.25 * math.sin(t * 0.9))
             + 7 * math.sin(5 * th + 2 + ph) + 5 * math.sin(2 * th + 0.5 * math.sin(t * 0.7)))
        ry = 1.0 if math.sin(th) < 0 else 1.55
        x = cx + math.cos(th) * r * scale * 1.05
        y = cy + math.sin(th) * r * scale * ry
        pts.append((x, y))
    out = smooth(pts, 2)
    final, skip = [], 0
    for i, (x, y) in enumerate(out):
        if skip:
            skip -= 1
            continue
        final.append((x, y))
        k = i // 2
        if i % 2 == 0 and k in spikes:
            th = -math.pi / 2 + 2 * math.pi * (k + 0.75) / n
            ln = 17 * spikes[k] * scale * (1 + 0.08 * math.sin(t * 1.8 + k))
            bx, by = out[(i + 1) % len(out)]
            final.append((bx + math.cos(th + 0.45) * ln, by + math.sin(th + 0.45) * ln))
            skip = 1
    return final


def band(j0, j1, f0, f1, w0, w1, slant=0.0):
    """A stripe across a limb, between two points along it."""
    def at(f, side):
        x = j0[0] + (j1[0] - j0[0]) * f
        y = j0[1] + (j1[1] - j0[1]) * f
        d = math.hypot(j1[0] - j0[0], j1[1] - j0[1]) or 1
        nx, ny = -(j1[1] - j0[1]) / d, (j1[0] - j0[0]) / d
        w = (w0 + (w1 - w0) * f) / 2
        return (x + nx * w * side, y + ny * w * side + slant * side)
    return [at(f0, 1), at(f1, 1), at(f1, -1), at(f0, -1)]


def figure(act, t, mood):
    """His body as a list of draw items, in his own 160x300 space."""
    p = pose(act, t, mood)
    dx, up, hd = p["dx"], p["bob"], p["head"]

    def b(pts):
        return [(x + dx, y + up) for x, y in pts]

    def h(pts):
        return b(rot(pts, *NECKP, hd))

    shapes = []          # (points, fill) of everything with an outline, back to front
    hair_o = h(hair_shape(t, 1.0))
    hair_i = h(hair_shape(t + 1.3, 0.74, 78, 52, 1.7))
    shapes += [(hair_o, K["hair"]), (hair_i, K["hair2"])]
    sl = arm(SH_L, EL_L, WR_L, p["al"], -0.22)
    sr = arm(SH_R, EL_R, WR_R, p["ar"], 0.22)
    lx = dx * 0.3
    legs, stripes = [], []
    for (hp, kn, an), col, toe in (((HIP_L, KNEE_L, ANK_L), K["suit"], -1), ((HIP_R, KNEE_R, ANK_R), K["pur2"], 1)):
        j = [(hp[0] + dx, hp[1] + up), (kn[0] + lx, kn[1] + up * 0.5), (an[0] + lx * 0.5, an[1])]
        legs.append((limb(j, [20, 12, 7]), col))
        ax, ay = j[2]
        legs.append(([(ax - 4.5, ay - 5), (ax + 4.5, ay - 5), (ax - 5 * toe, 294), (ax + 15 * toe, 296),
                      (ax + 5 * toe, 290)], K["suit2"] if toe < 0 else K["pur"]))
        if toe < 0:
            stripes.append((band(j[0], j[1], 0.25, 0.7, 20, 12, 4), K["white"]))
            stripes.append((band(j[1], j[2], 0.35, 0.55, 12, 7, -3), K["white"]))
        else:
            stripes.append((band(j[0], j[1], 0.45, 0.9, 20, 12, -4), K["suit"]))
            stripes.append((band(j[1], j[2], 0.2, 0.45, 12, 7, 3), K["white"]))
    shapes += legs
    torso = b([(57, 99), (80, 96), (103, 99), (106, 113), (97, 138), (89, 158), (96, 178), (80, 188),
               (64, 178), (71, 158), (63, 138), (54, 113)])
    shapes.append((smooth(torso, 3), K["suit"]))
    shapes.append((b(limb([(80, 84), (80, 101)], [11, 13])), K["suit"]))
    for s_, col in ((sl, K["suit"]), (sr, K["pur"])):
        sh, e, w, ang = s_
        shapes.append((b(limb([sh, e, w], [15, 11, 7])), col))
        shapes.append((b(claw(w[0], w[1], ang)), K["pur2"] if col == K["suit"] else K["suit2"]))
    face = [(66, 50), (80, 46), (94, 50), (97, 62), (93, 74), (84, 86), (80, 92), (76, 86), (67, 74), (63, 62)]
    shapes += [(h([(64, 59), (55, 50), (65, 69)]), K["skin"]), (h([(96, 59), (105, 50), (95, 69)]), K["skin"]),
               (h(face), K["skin"])]

    items = []
    for pts, _c in shapes:          # the glitchy echo behind him
        items.append(("poly", [(x + 3.5, y + 2.5) for x, y in pts], K["echo2"] if _c in (K["hair"], K["hair2"])
                      else K["echo"], 0.85))
    items.insert(0, ("oval", 80, 296, 44, 5, "#000000", 0.22))
    for pts, c in shapes:
        items.append(("poly", pts, c, 1.0, INK, 1.4))
        if c == K["hair2"] and pts is hair_i:
            rnd = random.Random(3)
            cx, cy = sum(x for x, _ in hair_o) / len(hair_o), sum(y for _, y in hair_o) / len(hair_o)
            for k in range(46):
                a_ = rnd.uniform(0, 2 * math.pi)
                rr = rnd.uniform(0.15, 0.85)
                x = cx + math.cos(a_) * 52 * rr
                y = cy - 8 + math.sin(a_) * (46 if math.sin(a_) < 0 else 70) * rr
                if 60 < x < 100 and 40 < y < 92:
                    continue
                r = rnd.uniform(0.6, 1.5)
                al = 0.55 + 0.45 * math.sin(t * 2.3 + k)
                items.append(("poly", [(x - r, y), (x, y - r), (x + r, y), (x, y + r)], K["white"], al))
    fringe = [(61, 60), (65, 50), (70, 57), (74, 49), (80, 59), (86, 49), (90, 57), (95, 50), (99, 60)]
    items.append(("poly", h([(58, 62), (60, 36), (100, 36), (102, 62)] [::-1][:0] + [(102, 62), (100, 36), (60, 36),
                                                                                      (58, 62)] + fringe),
                  K["hair2"], 1.0))
    items.append(("line", h(fringe), INK, 1.4))
    for pts, c in stripes:
        items.append(("poly", pts, c, 1.0, INK, 0.9))
    # chest lightning
    items.append(("poly", b([(59, 102), (76, 120), (71, 124), (80, 143), (89, 124), (84, 120), (101, 102),
                             (95, 101), (80, 115), (65, 101)]), K["white"], 1.0, INK, 1.0))
    items.append(("poly", b([(84, 100), (103, 99), (106, 113), (97, 138), (89, 158), (92, 140), (96, 118)]),
                  K["pur"], 1.0))
    # eyes
    e = p["eyes"]
    for sgn in (-1, 1):
        def m(pts):
            return h([(80 + sgn * (80 - x), y) for x, y in pts])
        if e in ("open", "blink"):
            if e == "open":
                items.append(("poly", m([(67, 60), (77, 64), (75, 68), (68, 66)]), K["eye"], 1.0, INK, 1.0))
                lk = p["look"] * 0.5 * -sgn
                items.append(("poly", m([(70 + lk, 63), (74 + lk, 64.5), (73 + lk, 66), (70 + lk, 65.5)]),
                              K["white"]))
            else:
                items.append(("line", m([(67, 64), (76, 65)]), INK, 1.8))
        elif e == "happy":
            items.append(("line", m([(67, 66), (71.5, 61.5), (76, 66)]), K["eye"], 2.6))
            items.append(("line", m([(67, 66), (71.5, 61.5), (76, 66)]), INK, 0.8))
        elif e == "sad":
            items.append(("poly", m([(67, 64), (77, 61), (76, 66), (68, 67)]), K["eye"], 1.0, INK, 1.0))
        elif e == "closed":
            items.append(("line", m([(67, 65), (71.5, 67), (76, 65)]), INK, 1.6))
        elif e == "dots":
            items.append(("poly", m([(70, 63), (73, 63), (73, 66), (70, 66)]), K["eye"], 1.0, INK, 0.8))
    # mouth
    if e in ("sad",) or mood == "sad":
        items.append(("line", h([(73, 79), (80, 76), (87, 79)]), INK, 1.6))
    elif e in ("closed", "dots"):
        items.append(("line", h([(75, 77), (85, 77)]), INK, 1.4))
    else:
        items.append(("poly", h([(67, 71), (80, 74), (93, 71), (89, 78), (80, 82), (71, 78)]), K["white"], 1.0,
                      INK, 1.2))
        items.append(("line", h([(69, 73.5), (72, 77), (75, 74.5), (78, 78), (81, 74.8), (84, 78), (87, 74.5),
                                 (90, 77), (92, 73)]), INK, 0.8))
    # a little glitch now and then
    if (t % 5.7) < 0.18:
        rnd = random.Random(int(t / 5.7))
        for _ in range(4):
            gx, gy = rnd.uniform(30, 120), rnd.uniform(20, 260)
            gw, gh = rnd.uniform(10, 34), rnd.uniform(3, 7)
            items.append(("poly", [(gx, gy), (gx + gw, gy), (gx + gw, gy + gh), (gx, gy + gh)],
                          rnd.choice([K["eye"], K["suit"], K["pur"], K["white"]]), 0.9))
    if p["ball"]:
        bx, by, spin = p["ball"]
        if act != "ball":
            bx, by = bx + dx, by + up
        ring = [(bx + 9 * math.cos(spin + k * math.pi / 4), by + 9 * math.sin(spin + k * math.pi / 4))
                for k in range(8)]
        items.append(("poly", ring, C["ball"], 1.0, INK, 1.2))
        items.append(("line", [ring[0], ring[4]], INK, 1.0))
        items.append(("line", [ring[2], ring[6]], INK, 1.0))
    if p["z"]:
        for k in range(3):
            ph = (t * 0.5 + k / 3) % 1.0
            items.append(("text", 108 + ph * 30, 40 - ph * 40, "z", C["vio"], 10 + ph * 10, 1 - ph))
    return items


ACTS = ["idle", "ball", "shoot", "spin", "wave", "dance", "jump", "look", "stretch", "sleep"]


def pose(act, t, mood):
    """Angles and offsets for one moment of an activity."""
    p = {"bob": math.sin(t * 2.2) * 1.6, "dx": 0.0, "head": math.sin(t * 0.7) * 0.04,
         "al": 0.08 + math.sin(t * 2.2) * 0.03, "ar": -0.08 - math.sin(t * 2.2) * 0.03,
         "eyes": "open", "look": 0.0, "ball": None, "z": False}
    if (t % 4.3) < 0.15:
        p["eyes"] = "blink"
    if act == "ball":
        ph = (t * 2.4) % 1.0
        p["ar"] = -0.35 - 0.25 * math.cos(ph * 2 * math.pi)
        hx, hy = rot([HAND_R], *SHOULDER_R, p["ar"])[0]
        bounce = abs(math.sin(ph * math.pi))
        p["ball"] = (hx + 6, hy + 14 + (288 - 12 - hy - 14) * (1 - bounce), t * 3)
        p["look"] = 2
    elif act == "spin":
        p["ar"] = -2.7 + math.sin(t * 3) * 0.05
        hx, hy = rot([HAND_R], *SHOULDER_R, p["ar"])[0]
        p["ball"] = (hx, hy - 16, t * 9)
        p["head"] = -0.1
        p["eyes"] = "happy"
    elif act == "wave":
        p["al"] = 2.5 + math.sin(t * 9) * 0.25
        p["eyes"] = "happy"
        p["head"] = 0.08
    elif act == "dance":
        s = math.sin(t * 5)
        p["dx"] = s * 5
        p["head"] = s * 0.12
        p["al"] = 0.8 + s * 0.5
        p["ar"] = -0.8 + s * 0.5
        p["bob"] = abs(math.cos(t * 5)) * -4
        p["eyes"] = "happy"
    elif act == "shoot":
        ph = (t * 0.6) % 1.0
        if ph < 0.35:
            k = ph / 0.35
            p["bob"] = 3 * math.sin(k * math.pi)
            p["al"], p["ar"] = 0.2 + 2.3 * k, -0.2 - 2.3 * k
            hx, hy = rot([HAND_R], *SHOULDER_R, p["ar"])[0]
            p["ball"] = (hx - 10, hy - 12, 0)
        else:
            k = (ph - 0.35) / 0.65
            p["al"], p["ar"] = 2.5 - 2.3 * min(1, k * 3), -2.5 + 2.3 * min(1, k * 3)
            p["bob"] = -14 * math.sin(min(1, k * 2.5) * math.pi)
            x0, y0 = rot([HAND_R], *SHOULDER_R, -2.5)[0]
            if k < 0.75:
                q = k / 0.75
                p["ball"] = (x0 - 10 - 150 * q, y0 - 12 - 120 * math.sin(q * math.pi) + 60 * q, t * 6)
            p["eyes"] = "happy" if k > 0.6 else "open"
            p["look"] = -3
    elif act == "jump":
        ph = (t * 1.6) % 1.0
        p["bob"] = -22 * abs(math.sin(ph * math.pi))
        p["al"], p["ar"] = 0.4 + 1.6 * abs(math.sin(ph * math.pi)), -0.4 - 1.6 * abs(math.sin(ph * math.pi))
        p["eyes"] = "happy"
    elif act == "stretch":
        k = min(1.0, (math.sin(t * 0.9) + 1) / 1.6)
        p["al"], p["ar"] = 0.1 + 2.7 * k, -0.1 - 2.7 * k
        p["bob"] = -3 * k
        p["eyes"] = "closed" if k > 0.8 else "open"
        p["head"] = -0.08 * k
    elif act == "look":
        p["look"] = 3 * math.sin(t * 1.3)
        p["head"] = 0.12 * math.sin(t * 1.3)
    elif act == "sleep":
        p["head"] = 0.32
        p["eyes"] = "closed"
        p["al"], p["ar"] = 0.02, -0.02
        p["bob"] = math.sin(t * 1.1) * 1.2
        p["z"] = True
    if mood in ("think", "work"):
        p["eyes"] = "dots"
        p["al"], p["ar"] = -0.42, 0.42 + math.sin(t * 4) * 0.03
    elif mood == "happy":
        p["eyes"] = "happy"
    elif mood == "sad":
        p["eyes"] = "sad"
    elif mood == "ask":
        p["head"], p["eyes"] = -0.12, "open"
    return p


def squash(items, sx, sy):
    """Squeeze him toward his middle, for teleporting."""
    def f(pts):
        return [(80 + (x - 80) * sx, 296 - (296 - y) * sy) for x, y in pts]
    out = []
    for it in items:
        k = it[0]
        if k in ("poly", "line"):
            out.append((k, f(it[1])) + tuple(it[2:]))
        elif k == "oval":
            out.append(("oval", it[1], it[2], it[3] * max(sx, 0.05), it[4], it[5], it[6]))
        elif k == "text":
            out.append(it)
    return out


def teleport_fx(p, t):
    """A light beam, a ring and rising sparks. p goes 0 to 1 and back."""
    glow = math.sin(min(1.0, p) * math.pi)
    w = 14 + 40 * p
    items = [("poly", [(80 - w, -SY), (80 + w, -SY), (80 + w * 0.6, 296), (80 - w * 0.6, 296)], C["glow"], 0.45 * glow),
             ("poly", [(80 - w * 0.3, -SY), (80 + w * 0.3, -SY), (80 + w * 0.2, 296), (80 - w * 0.2, 296)],
              "#ffffff", 0.7 * glow),
             ("oval", 80, 294, 30 + 50 * p, 6 + 8 * p, C["glow"], 0.8 * glow),
             ("oval", 80, 294, 14 + 26 * p, 3 + 4 * p, "#ffffff", 0.9 * glow)]
    rnd = random.Random(7)
    for k in range(22):
        sx = 80 + (rnd.random() - 0.5) * 130
        sp = 0.5 + rnd.random()
        y = 290 - ((p * sp + rnd.random() * 0.3) % 1.0) * 300
        r = 2 + rnd.random() * 3
        col = rnd.choice([C["glow"], "#ffffff", C["vio"], C["blue2"]])
        items.append(("poly", [(sx, y - r * 1.6), (sx + r, y), (sx, y + r * 1.6), (sx - r, y)], col, glow))
    return items


def place(items, ox, oy):
    out = []
    for it in items:
        k = it[0]
        if k == "poly":
            out.append(("poly", [(x + ox, y + oy) for x, y in it[1]]) + tuple(it[2:]))
        elif k == "line":
            out.append(("line", [(x + ox, y + oy) for x, y in it[1]], it[2], it[3]))
        elif k == "oval":
            out.append(("oval", it[1] + ox, it[2] + oy, it[3], it[4], it[5], it[6]))
        elif k == "text":
            out.append(("text", it[1] + ox, it[2] + oy) + tuple(it[3:]))
    return out


def wrap(text, n=44):
    out = []
    for para in text.split("\n"):
        if para.startswith("  "):
            out.append(para[:50])
            continue
        cur = ""
        for word in para.split(" "):
            while len(word) > n:
                if cur:
                    out.append(cur)
                    cur = ""
                out.append(word[:n])
                word = word[n:]
            if len(cur) + len(word) + (1 if cur else 0) > n:
                out.append(cur)
                cur = word
            else:
                cur = word if not cur else cur + " " + word
        out.append(cur)
    return out[:12]


def bubble(text, buttons, entry):
    """Speech bubble items, and the clickable button boxes."""
    x, y, w = BUBBLE
    lines = wrap(text)
    room = int((SY - 26 - (34 if entry else 0) - (38 if buttons else 0)) // 18)
    if len(lines) > room:
        lines = lines[:room - 1] + [lines[room - 1][:40] + "..."]
    h = 18 + 18 * len(lines) + (34 if entry else 0) + (38 if buttons else 0)
    y = SY - 4 - h
    y = max(y, 4)
    items = [("rrect", x, y, w, h, 14, C["bub"], C["bubline"]),
             ("poly", [(SX + 62, y + h - 1), (SX + 82, y + h - 1), (SX + 74, y + h + 14)], C["bub"]),
             ("line", [(SX + 62, y + h), (SX + 74, y + h + 14), (SX + 82, y + h)], C["bubline"], 2)]
    ty = y + 12
    for i, ln in enumerate(lines):
        mono = ln.startswith(("$ ", "  "))
        items.append(("label", x + 14, ty, ln, C["dim"] if ln.startswith("$ ") else C["text"], mono))
        ty += 18
    boxes = []
    entry_box = None
    if entry:
        entry_box = (x + 12, ty + 4, w - 24, 26)
        ty += 34
    if buttons:
        bx = x + w - 12
        for label, key in reversed(buttons):
            bw = 20 + 8 * len(label)
            bx -= bw
            prim = key in ("run", "yes", "send")
            items.append(("rrect", bx, ty + 6, bw, 26, 13, C["btn"] if prim else C["btn2"], C["btn"]))
            items.append(("label", bx + 10, ty + 11, label, "#ffffff" if prim else C["text"], False))
            boxes.append((bx, ty + 6, bw, 26, key))
            bx -= 8
    return items, boxes, entry_box, (x, y, w, h)


ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def clean(s):
    return ANSI.sub("", s).replace("\r", "")


# ── talking ───────────────────────────────────────────────────────────────
class Voice:
    def __init__(self):
        self.on = True
        try:
            with open(CONF) as f:
                self.on = f.read().strip() != "off"
        except OSError:
            pass
        self.proc = None

    def save(self):
        try:
            os.makedirs(DATA, exist_ok=True)
            with open(CONF, "w") as f:
                f.write("on" if self.on else "off")
        except OSError:
            pass

    def say(self, text):
        if not self.on:
            return
        text = re.sub(r"[*$]", "", text)[:200]
        try:
            if self.proc and self.proc.poll() is None:
                self.proc.terminate()
        except OSError:
            pass
        cmd = None
        if os.name == "nt":
            ps = ("Add-Type -AssemblyName System.Speech;$s=New-Object System.Speech.Synthesis.SpeechSynthesizer;"
                  "try{$s.SelectVoiceByHints('Male')}catch{};$s.Rate=1;$s.Speak($args[0])")
            cmd = ["powershell", "-NoProfile", "-Command", ps, text]
        elif shutil.which("espeak-ng") or shutil.which("espeak"):
            cmd = [shutil.which("espeak-ng") or shutil.which("espeak"), "-v", "en-us+m3", "-p", "45", "-s", "165", text]
        elif shutil.which("spd-say"):
            cmd = ["spd-say", "-t", "male1", "-p", "0", text]
        if cmd:
            try:
                kw = {"creationflags": 0x08000000} if os.name == "nt" else {}
                self.proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, **kw)
            except OSError:
                self.proc = None


# ── the brain: shared by both window kinds ────────────────────────────────
class Cepro:
    def __init__(self, ebin, bash, backend):
        self.ebin, self.bash, self.ui = ebin, bash, backend
        self.voice = Voice()
        self.t0 = time.time()
        self.act, self.act_until = "idle", 0
        self.mood = None
        self.text, self.buttons, self.entry, self.until = "", [], False, 0
        self.boxes, self.entry_box, self.bub_rect = [], None, None
        self.last_talk = 0
        self.last_touch = time.time() - 30
        self.pending = None
        self.pokes = []
        self.busy = False
        self.fx = None
        self.next_tp = time.time() + float(os.environ.get("E_CEPRO_TP") or random.uniform(60, 150))

    # speech bubble
    def show(self, text, buttons=(), entry=False, secs=6, speak=True, mood=None):
        self.text, self.buttons, self.entry = text, list(buttons), entry
        self.until = time.time() + secs if secs else 0
        self.mood = mood
        if speak:
            self.voice.say(text.split("\n")[0])
            self.last_talk = time.time()
        self.ui.relayout()

    def hide(self):
        self.text, self.buttons, self.entry, self.mood = "", [], False, None
        self.ui.relayout()

    def scene(self):
        t = time.time() - self.t0
        now = time.time()
        if self.text and self.until and now > self.until and not self.entry and not self.buttons:
            self.hide()
        if now > self.act_until and not self.busy and not self.fx:
            self.next_act(now)
        fig = figure(self.act if not self.mood else "idle", t, self.mood)
        if self.fx:
            kind, start = self.fx
            p = min(1.0, (now - start) / 0.7)
            q = p if kind in ("out", "vanish") else 1 - p
            fig = (squash(fig, max(0.0, 1 - q * 1.05), 1 + 0.35 * q) if q < 0.95 else []) + teleport_fx(q, t)
            self.advance()
        items = place(fig, SX, SY)
        if self.text:
            b, self.boxes, self.entry_box, self.bub_rect = bubble(self.text, self.buttons, self.entry)
            items = b + items
        else:
            self.boxes, self.entry_box, self.bub_rect = [], None, None
        return items

    def advance(self):
        """Finish an effect on time, even when nothing is being drawn (off screen)."""
        if self.fx and self.fx[0] != "gone" and time.time() - self.fx[1] >= 0.7:
            self.fx_done(self.fx[0])

    def fx_done(self, kind):
        now = time.time()
        if kind == "out":
            self.ui.teleport_move()
            self.fx = ("in", now)
        elif kind == "vanish":
            self.fx = ("gone", now)
            self.ui.after(300, self.ui.quit)
        elif kind == "in":
            self.fx = None
            self.ui.relayout()

    def teleport(self):
        if self.fx or self.busy or self.text or not self.ui.can_move():
            return False
        self.fx = ("out", time.time())
        self.next_tp = time.time() + random.uniform(90, 300)
        if time.time() - self.last_talk > 30 and random.random() < 0.5:
            self.voice.say(line("teleport"))
            self.last_talk = time.time()
        return True

    def vanish(self):
        if self.fx and self.fx[0] in ("vanish", "gone"):
            return
        self.hide()
        self.voice.say(line("vanish"))
        self.fx = ("vanish", time.time())

    def next_act(self, now):
        if now > self.next_tp and now - self.last_touch > 20 and self.act != "sleep" and self.teleport():
            return
        idle_for = now - self.last_touch
        if idle_for > 600:
            act = "sleep"
        else:
            act = random.choices(ACTS[:-1], weights=[6, 3, 2, 1, 1, 1, 1, 2, 1])[0]
        self.act = act
        self.act_until = now + random.uniform(7, 14)
        if not self.text and now - self.last_talk > 50 and random.random() < 0.35:
            kind = {"shoot": "ball", "jump": "dance", "stretch": "idle"}.get(act, act)
            self.show(line(kind), secs=5)

    def region(self):
        rects = [(SX + 18, SY - 4, 130, 304)]
        if self.bub_rect:
            x, y, w, h = self.bub_rect
            rects.append((x, y, w, h + 16))
        return rects

    # input
    def touch(self):
        self.last_touch = time.time()
        if self.act == "sleep":
            self.act, self.act_until = "idle", time.time() + 8
            return True
        return False

    def click(self, x, y):
        for bx, by, bw, bh, key in self.boxes:
            if bx <= x <= bx + bw and by <= y <= by + bh:
                self.button(key)
                return
        if self.bub_rect:
            bx, by, bw, bh = self.bub_rect
            if bx <= x <= bx + bw and by <= y <= by + bh:
                return
        if not (SX + 18 <= x <= SX + 148 and SY - 4 <= y <= SY + 300):
            return
        if self.touch():
            self.show(line("wake"), secs=3)
            return
        now = time.time()
        self.pokes = [p for p in self.pokes if now - p < 2] + [now]
        if len(self.pokes) >= 3:
            self.pokes = []
            self.show(line("poke"), secs=3, mood="happy")
            return
        if self.busy:
            return
        self.ask()

    def ask(self):
        self.show(line("ask"), buttons=[("Never mind", "close"), ("Go", "send")], entry=True, secs=0, mood="ask")
        self.ui.focus_entry()

    def button(self, key):
        self.touch()
        if key == "close":
            self.hide()
        elif key == "send":
            self.submit(self.ui.entry_text())
        elif key == "run":
            self.run()
        elif key == "no":
            self.pending = None
            self.show(line("cancel"), secs=3)
        elif key == "bye-yes":
            self.goodbye()
        elif key == "ok":
            self.hide()

    def submit(self, text):
        text = text.strip()
        if not text:
            return
        self.ui.clear_entry()
        if text.lower().strip(" .!?") in ("hello cepro", "hi cepro", "hey cepro"):
            self.show("That's me! Hi!", secs=4, mood="happy")
            return
        if text.lower().strip(" .!?") in ("bye cepro", "goodbye cepro"):
            self.ask_bye()
            return
        self.busy = True
        self.show(line("think"), secs=0, speak=False, mood="think")
        threading.Thread(target=self._check, args=(text,), daemon=True).start()

    def _e(self, args, feed="", timeout=None):
        env = dict(os.environ, E_FROM_CEPRO="1", NO_COLOR="1", TERM="dumb")
        kw = {}
        if os.name == "nt":
            kw["creationflags"] = 0x08000000
        else:
            kw["start_new_session"] = True
        r = subprocess.run([self.bash, self.ebin] + args, input=feed, capture_output=True, text=True,
                           env=env, timeout=timeout, **kw)
        return r.returncode, clean(r.stdout + r.stderr)

    def _check(self, text):
        try:
            rc, out = self._e(["-n", text], timeout=30)
        except (OSError, subprocess.SubprocessError):
            rc, out = 1, ""
        self.ui.later(lambda: self._checked(text, rc, out))

    def _checked(self, text, rc, out):
        self.busy = False
        cmd, why = "", ""
        lines = [ln.strip() for ln in out.splitlines() if ln.strip()]
        for i, ln in enumerate(lines):
            if ln.startswith("→"):
                cmd = ln[1:].strip()
                if i + 1 < len(lines) and not lines[i + 1].startswith(("Dry run", "→")):
                    why = lines[i + 1]
                break
        if not cmd:
            msg = " ".join(ln for ln in lines if "Dry run" not in ln)
            msg = re.sub(r"^e:\s*", "", msg)
            if not msg or "not sure" in msg:
                self.pending = None
                self.show(line("confused"), buttons=[("Okay", "ok")], secs=0, mood="sad")
            else:
                self.show(msg, buttons=[("Okay", "ok")], secs=0)
            return
        self.pending = (text, cmd)
        say = line("confirm")
        body = say + "\n$ " + cmd + ("\n" + why if why else "")
        self.show(body, buttons=[("No", "no"), ("Run it", "run")], secs=0, speak=False)
        self.voice.say(say)

    def needs_terminal(self, cmd):
        if re.search(r"(^|[;&|]\s*|\s)(sudo|doas|pkexec|run0)\s", cmd + " "):
            return not os.path.exists(os.environ.get("E_SUDOERS_FILE", "/etc/sudoers.d/e-ultra"))
        return bool(re.search(r"\b(fzf|dialog|whiptail|less|nano|vim?|htop|btop|top)\b", cmd))

    def run(self):
        if not self.pending:
            return
        text, cmd = self.pending
        self.pending = None
        if self.needs_terminal(cmd) and self.terminal(text):
            self.show(line("terminal"), secs=6, mood="happy")
            return
        self.busy = True
        self.show("On it...", secs=0, speak=False, mood="work")
        threading.Thread(target=self._run, args=(text,), daemon=True).start()

    def _run(self, text):
        try:
            rc, out = self._e([text], feed="y\n", timeout=3600)
        except subprocess.TimeoutExpired:
            rc, out = 1, "It took too long, so I stopped."
        except OSError as err:
            rc, out = 1, str(err)
        self.ui.later(lambda: self._ran(rc, out))

    def _ran(self, rc, out):
        self.busy = False
        lines, skip = [], False
        for ln in out.splitlines():
            if ln.strip().startswith("→"):
                skip = True
                continue
            if skip:
                skip = False
                continue
            if ln.strip() and "[y/N]" not in ln:
                lines.append(ln.rstrip())
        lines = [ln for ln in lines[-6:] if not ln.strip().startswith(("Dry run", "Run it?"))]
        pad = min((len(ln) - len(ln.lstrip()) for ln in lines), default=0)
        tail = "\n".join("  " + ln[pad:] for ln in lines)
        if rc == 0:
            self.show(line("done") + ("\n" + tail if tail else ""), buttons=[("Thanks", "ok")], secs=0,
                      speak=False, mood="happy")
            self.voice.say(self.text.split("\n")[0])
        else:
            self.show(line("fail") + ("\n" + tail if tail else ""), buttons=[("Okay", "ok")], secs=0,
                      speak=False, mood="sad")
            self.voice.say(self.text.split("\n")[0])

    def terminal(self, text):
        quoted = "'" + text.replace("'", "'\\''") + "'"
        inner = f"\"{self.bash}\" \"{self.ebin}\" {quoted}; echo; read -rp 'Press Enter to close. ' _"
        if os.name == "nt":
            mintty = shutil.which("mintty")
            try:
                if mintty:
                    subprocess.Popen([mintty, "-e", self.bash, "-c", inner])
                else:
                    subprocess.Popen(["cmd", "/c", "start", "", self.bash, "-c", inner])
                return True
            except OSError:
                return False
        opts = []
        term = os.environ.get("TERMINAL")
        if term and shutil.which(term):
            opts.append([term, "-e", "bash", "-c", inner])
        for name, pre in (("kitty", []), ("foot", []), ("alacritty", ["-e"]), ("ghostty", ["-e"]),
                          ("wezterm", ["start", "--"]), ("konsole", ["-e"]), ("gnome-terminal", ["--"]),
                          ("kgx", ["--"]), ("ptyxis", ["--"]), ("xfce4-terminal", ["-x"]),
                          ("x-terminal-emulator", ["-e"]), ("xterm", ["-e"])):
            if shutil.which(name):
                opts.append([name] + pre + ["bash", "-c", inner])
        for o in opts:
            try:
                subprocess.Popen(o, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return True
            except OSError:
                continue
        return False

    # menu actions
    def toggle_voice(self):
        self.voice.on = not self.voice.on
        self.voice.save()
        if self.voice.on:
            self.show(line("unmute"), secs=3)
        else:
            self.show(line("mute"), secs=3, speak=False)

    def ask_bye(self):
        self.show("Remove me from your computer? I won't start when you log in anymore.",
                  buttons=[("Stay", "ok"), ("Remove", "bye-yes")], secs=0, mood="sad")

    def goodbye(self):
        self.show(line("bye"), secs=0, mood="happy")
        def go():
            try:
                self._e(["bye", "cepro"], feed="y\n", timeout=30)
            except (OSError, subprocess.SubprocessError):
                pass
            self.ui.later(self.ui.quit)
        self.ui.after(1800, lambda: threading.Thread(target=go, daemon=True).start())


# ── GTK window (Linux) ────────────────────────────────────────────────────
def hexrgb(c):
    c = c.lstrip("#")
    return tuple(int(c[i:i + 2], 16) / 255 for i in (0, 2, 4))


def cairo_draw(cr, items):
    import cairo
    for it in items:
        k = it[0]
        if k == "poly":
            a = it[3] if len(it) > 3 else 1.0
            if a <= 0.01:
                continue
            cr.set_source_rgba(*hexrgb(it[2]), a)
            cr.move_to(*it[1][0])
            for pt in it[1][1:]:
                cr.line_to(*pt)
            cr.close_path()
            if len(it) > 4 and it[4]:
                cr.fill_preserve()
                cr.set_source_rgb(*hexrgb(it[4]))
                cr.set_line_width(it[5])
                cr.set_line_join(cairo.LINE_JOIN_ROUND)
                cr.stroke()
            elif a < 1.0:
                cr.fill()
            else:
                cr.fill_preserve()
                cr.set_line_width(0.6)
                cr.stroke()
        elif k == "line":
            cr.set_source_rgb(*hexrgb(it[2]))
            cr.set_line_width(it[3])
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.move_to(*it[1][0])
            for pt in it[1][1:]:
                cr.line_to(*pt)
            cr.stroke()
        elif k == "oval":
            cr.save()
            cr.translate(it[1], it[2])
            cr.scale(it[3], it[4])
            cr.arc(0, 0, 1, 0, 2 * math.pi)
            cr.restore()
            cr.set_source_rgba(*hexrgb(it[5]), it[6])
            cr.fill()
        elif k == "rrect":
            x, y, w, h, r = it[1:6]
            cr.new_sub_path()
            cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
            cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
            cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
            cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
            cr.close_path()
            cr.set_source_rgb(*hexrgb(it[6]))
            cr.fill_preserve()
            cr.set_source_rgb(*hexrgb(it[7]))
            cr.set_line_width(2)
            cr.stroke()
        elif k == "label":
            cr.select_font_face("monospace" if it[5] else "sans-serif", cairo.FONT_SLANT_NORMAL,
                                cairo.FONT_WEIGHT_NORMAL)
            cr.set_font_size(12.5 if it[5] else 13.5)
            cr.set_source_rgb(*hexrgb(it[4]))
            cr.move_to(it[1], it[2] + 12)
            cr.show_text(it[3])
        elif k == "text":
            cr.select_font_face("sans-serif", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
            cr.set_font_size(it[5])
            cr.set_source_rgba(*hexrgb(it[4]), max(0.0, it[6]))
            cr.move_to(it[1], it[2])
            cr.show_text(it[3])


class GtkUI:
    def __init__(self, ebin, bash):
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("Gdk", "3.0")
        from gi.repository import Gtk, Gdk, GLib
        import cairo
        self.Gtk, self.Gdk, self.GLib, self.cairo = Gtk, Gdk, GLib, cairo
        GLib.set_prgname("cepro")
        self.ls = self.layer_shell(gi)
        self.front = os.path.exists(os.path.join(DATA, "front"))
        self.s = Cepro(ebin, bash, self)
        w = self.win = Gtk.Window(title="Cepro")
        w.set_default_size(W, H)
        w.set_size_request(W, H)
        w.set_resizable(False)
        w.set_decorated(False)
        w.set_keep_above(True)
        w.set_skip_taskbar_hint(True)
        w.set_skip_pager_hint(True)
        w.stick()
        w.set_app_paintable(True)
        scr = w.get_screen()
        vis = scr.get_rgba_visual()
        self.alpha = bool(vis and scr.is_composited())
        if vis:
            w.set_visual(vis)
        self.lx = self.ly = 0
        self.keys = None
        if self.ls:
            LS = self.ls
            LS.init_for_window(w)
            LS.set_namespace(w, "cepro")
            LS.set_anchor(w, LS.Edge.TOP, True)
            LS.set_anchor(w, LS.Edge.LEFT, True)
            LS.set_exclusive_zone(w, -1)
            mon = self.Gdk.Display.get_default().get_monitor(0)
            if mon:
                LS.set_monitor(w, mon)
            self.set_layer()
            self.set_keys(False)
        ov = Gtk.Overlay()
        w.add(ov)
        da = self.da = Gtk.DrawingArea()
        da.set_size_request(W, H)
        da.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK |
                      Gdk.EventMask.POINTER_MOTION_MASK)
        da.connect("draw", self.on_draw)
        da.connect("button-press-event", self.on_press)
        da.connect("button-release-event", self.on_release)
        da.connect("motion-notify-event", self.on_motion)
        ov.add(da)
        e = self.entryw = Gtk.Entry()
        e.set_placeholder_text("e.g. how much ram do I have")
        e.set_halign(Gtk.Align.START)
        e.set_valign(Gtk.Align.START)
        e.connect("activate", lambda *_: self.s.submit(e.get_text()))
        e.connect("key-press-event", self.on_key)
        css = Gtk.CssProvider()
        css.load_from_data(b"entry{background:#ffffff;color:#1d1748;border:2px solid #6a4fd8;"
                           b"border-radius:10px;padding:2px 8px;min-height:20px;}")
        e.get_style_context().add_provider(css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        ov.add_overlay(e)
        e.set_no_show_all(True)
        w.connect("destroy", lambda *_: self.quit())
        w.connect("map-event", lambda *_: self.GLib.timeout_add(250, self.place_window))
        self.press = None
        self.dragged = False
        self.watch_until = 0
        self.mode = self._mode()
        self.frame = 0
        w.show_all()
        GLib.timeout_add(50, self.tick)
        GLib.timeout_add(1200, lambda: self.s.show(line("hello"), secs=6, mood="happy") and False)

    def layer_shell(self, gi):
        """On Hyprland, Sway, KDE and others he lives on the desktop itself, not in a window."""
        if "Wayland" not in type(self.Gdk.Display.get_default()).__name__ or os.environ.get("E_CEPRO_NO_LAYER"):
            return None
        try:
            gi.require_version("GtkLayerShell", "0.1")
            from gi.repository import GtkLayerShell
        except (ValueError, ImportError):
            return None
        if hasattr(GtkLayerShell, "is_supported") and not GtkLayerShell.is_supported():
            return None
        return GtkLayerShell

    def set_layer(self, talking=False):
        if self.ls:
            L = self.ls.Layer
            self.ls.set_layer(self.win, L.TOP if (self.front or talking) else L.BOTTOM)

    def set_keys(self, on):
        """Take the keyboard only while he's asking what to do."""
        if not self.ls or self.keys == on:
            return
        self.keys = on
        self.set_layer(talking=on)
        LS = self.ls
        if hasattr(LS, "set_keyboard_mode"):
            LS.set_keyboard_mode(self.win, LS.KeyboardMode.EXCLUSIVE if on else LS.KeyboardMode.NONE)
        else:
            LS.set_keyboard_interactivity(self.win, on)

    def toggle_front(self):
        self.front = not self.front
        f = os.path.join(DATA, "front")
        try:
            if self.front:
                open(f, "w").close()
            elif os.path.exists(f):
                os.remove(f)
        except OSError:
            pass
        self.set_layer()
        self.s.show("Okay, I'll stay in front of your windows." if self.front else
                    "Okay, I'll stay on the desktop, behind your windows.", secs=4)

    def _mode(self):
        if self.ls:
            return "layer"
        if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") and shutil.which("hyprctl"):
            return "hypr"
        if os.environ.get("SWAYSOCK") and shutil.which("swaymsg"):
            return "sway"
        if "X11" in type(self.Gdk.Display.get_default()).__name__:
            return "x11"
        return "none"

    def _json(self, cmd):
        import json
        try:
            return json.loads(subprocess.run(cmd, capture_output=True, text=True, timeout=3).stdout or "null")
        except (OSError, ValueError, subprocess.SubprocessError):
            return None

    def monitors(self):
        """Screen areas as (x, y, w, h), the focused one first."""
        out = []
        if self.mode == "layer":
            mon = self.Gdk.Display.get_default().get_monitor(0)
            if mon:
                g = mon.get_geometry()
                out.append((g.x, g.y, g.width, g.height))
        elif self.mode == "hypr":
            for m in self._json(["hyprctl", "monitors", "-j"]) or []:
                try:
                    sc = m.get("scale", 1) or 1
                    mw, mh = int(m["width"] / sc), int(m["height"] / sc)
                    if m.get("transform", 0) % 2:
                        mw, mh = mh, mw
                    r = (m["x"], m["y"], mw, mh)
                    out.insert(0, r) if m.get("focused") else out.append(r)
                except (KeyError, TypeError):
                    pass
        elif self.mode == "sway":
            for m in self._json(["swaymsg", "-t", "get_outputs"]) or []:
                if m.get("active") and m.get("rect"):
                    r = m["rect"]
                    rr = (r["x"], r["y"], r["width"], r["height"])
                    out.insert(0, rr) if m.get("focused") else out.append(rr)
        else:
            d = self.Gdk.Display.get_default()
            for i in range(d.get_n_monitors()):
                g = d.get_monitor(i).get_workarea()
                out.append((g.x, g.y, g.width, g.height))
        return out

    def position(self):
        if self.mode == "layer":
            mons = self.monitors()
            mx, my = mons[0][:2] if mons else (0, 0)
            return (mx + self.lx, my + self.ly)
        if self.mode == "hypr":
            for c in self._json(["hyprctl", "clients", "-j"]) or []:
                if c.get("title") == "Cepro" and c.get("pid") == os.getpid():
                    return tuple(c["at"])
        elif self.mode == "sway":
            def walk(n):
                if n.get("name") == "Cepro" and n.get("pid") == os.getpid():
                    r = n["rect"]
                    return (r["x"], r["y"])
                for k in n.get("nodes", []) + n.get("floating_nodes", []):
                    f = walk(k)
                    if f:
                        return f
                return None
            return walk(self._json(["swaymsg", "-t", "get_tree"]) or {})
        elif self.mode == "x11":
            return tuple(self.win.get_position())
        return None

    def move(self, x, y):
        x, y = int(x), int(y)
        if self.mode == "layer":
            mons = self.monitors()
            mx, my = mons[0][:2] if mons else (0, 0)
            self.lx, self.ly = x - mx, y - my
            self.ls.set_margin(self.win, self.ls.Edge.LEFT, self.lx)
            self.ls.set_margin(self.win, self.ls.Edge.TOP, self.ly)
        elif self.mode == "hypr":
            subprocess.run(["hyprctl", "dispatch", "movewindowpixel", f"exact {x} {y},pid:{os.getpid()}"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif self.mode == "sway":
            subprocess.run(["swaymsg", f'[pid={os.getpid()}] move absolute position {x} {y}'],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif self.mode == "x11":
            self.win.move(x, y)

    def place_window(self):
        if self.mode == "hypr":
            sel = f"pid:{os.getpid()}"
            for c in (["setfloating", sel], ["pin", sel], ["resizewindowpixel", f"exact {W} {H},{sel}"],
                      ["setprop", sel, "noborder", "1"], ["setprop", sel, "noshadow", "1"],
                      ["setprop", sel, "rounding", "0"], ["setprop", sel, "noblur", "1"]):
                subprocess.run(["hyprctl", "dispatch"] + c, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        elif self.mode == "sway":
            subprocess.run(["swaymsg", f'[pid={os.getpid()}] floating enable, sticky enable, border none, '
                            f'resize set {W} {H}'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        mons = self.monitors()
        if mons:
            mx, my, mw, mh = mons[0]
            self.move(mx + mw - W - 16, my + mh - H - 8)
        self.relayout()
        return False

    def can_move(self):
        return self.mode != "none" and bool(self.monitors())

    def teleport_move(self):
        mons = self.monitors()
        if not mons:
            return
        mx, my, mw, mh = mons[0]
        x = mx + random.randint(0, max(0, mw - W))
        y = my + random.randint(int(mh * 0.25), max(int(mh * 0.25), mh - H - 8))
        self.move(x, y)

    def offscreen(self, keep=0.4):
        """True when most of him has been dragged off every screen."""
        pos = self.position()
        mons = self.monitors()
        if not pos or not mons:
            return False
        fx, fy, fw, fh = pos[0] + SX + 20, pos[1] + SY, 120, 300
        seen = 0
        for mx, my, mw, mh in mons:
            ox = max(0, min(fx + fw, mx + mw) - max(fx, mx))
            oy = max(0, min(fy + fh, my + mh) - max(fy, my))
            seen += ox * oy
        return seen < fw * fh * keep

    def watch_drag(self):
        if time.time() > self.watch_until:
            return False
        if self.offscreen():
            self.s.vanish()
            return False
        return True

    def tick(self):
        self.s.advance()
        self.da.queue_draw()
        return True

    def on_draw(self, wid, cr):
        cr.set_operator(self.cairo.OPERATOR_SOURCE)
        if self.alpha:
            cr.set_source_rgba(0, 0, 0, 0)
        else:
            cr.set_source_rgb(*hexrgb("#1b1640"))
        cr.paint()
        cr.set_operator(self.cairo.OPERATOR_OVER)
        items = self.s.scene()
        cairo_draw(cr, items)
        if not self.alpha:
            self.frame += 1
            if self.frame % 3 == 0:
                self.cut_shape(items)
        if self.s.entry_box:
            x, y, w, h = self.s.entry_box
            e = self.entryw
            if not e.get_visible() or e.get_margin_top() != int(y):
                e.set_margin_start(int(x))
                e.set_margin_top(int(y))
                e.set_size_request(int(w), int(h))
                e.show()
        elif self.entryw.get_visible():
            self.entryw.hide()
            self.set_keys(False)
        return False

    def cut_shape(self, items):
        """With no compositor, cut the window to his outline so no box shows."""
        try:
            surf = self.cairo.ImageSurface(self.cairo.FORMAT_ARGB32, W, H)
            cairo_draw(self.cairo.Context(surf), items)
            reg = self.Gdk.cairo_region_create_from_surface(surf)
            self.win.shape_combine_region(reg)
        except (TypeError, AttributeError):
            pass

    def relayout(self):
        self.s.scene()
        if not self.alpha:
            return
        try:
            reg = self.cairo.Region([self.cairo.RectangleInt(int(x), int(y), int(w), int(h))
                                     for x, y, w, h in self.s.region()])
            self.win.input_shape_combine_region(reg)
        except (TypeError, AttributeError):
            pass

    def on_press(self, wid, ev):
        if ev.button == 3:
            self.menu(ev)
            return True
        if ev.button == 1:
            self.press = (ev.x, ev.y, ev.x_root, ev.y_root, ev.time)
            self.dragged = False
        return True

    def on_motion(self, wid, ev):
        if self.press and not self.dragged:
            x, y, xr, yr, t = self.press
            in_fig = SX + 18 <= x <= SX + 148 and SY - 4 <= y <= SY + 300
            if in_fig and abs(ev.x - x) + abs(ev.y - y) > 8:
                self.dragged = True
                self.s.touch()
                self.s.show(line("drag"), secs=2)
                if self.mode == "layer":
                    return True
                self.win.begin_move_drag(1, int(xr), int(yr), t)
                if self.watch_until < time.time():
                    self.GLib.timeout_add(700, self.watch_drag)
                self.watch_until = time.time() + 12
        elif self.press and self.dragged and self.mode == "layer":
            x, y = self.press[:2]
            px, py = self.position()
            self.move(px + ev.x - x, py + ev.y - y)
        return True

    def on_release(self, wid, ev):
        if ev.button == 1 and self.press and not self.dragged:
            self.s.click(ev.x, ev.y)
        elif self.press and self.dragged and self.mode == "layer" and self.offscreen(keep=0.55):
            self.s.vanish()
        self.press = None
        return True

    def on_key(self, wid, ev):
        if ev.keyval == self.Gdk.KEY_Escape:
            self.s.hide()
            return True
        return False

    def menu(self, ev):
        Gtk = self.Gtk
        m = Gtk.Menu()
        items = [("Ask Cepro something", self.s.ask),
                 ("Stop talking" if self.s.voice.on else "Talk again", self.s.toggle_voice)]
        if self.ls:
            items.append(("Stay on the desktop" if self.front else "Stay in front of windows", self.toggle_front))
        items += [("Hide until next login", self.quit), ("Remove Cepro", self.s.ask_bye)]
        for label, fn in items:
            it = Gtk.MenuItem(label=label)
            it.connect("activate", lambda _i, f=fn: f())
            m.append(it)
        m.show_all()
        m.popup_at_pointer(ev)
        self._menu = m

    def focus_entry(self):
        self.set_keys(True)
        self.GLib.timeout_add(80, lambda: (self.win.present(), self.entryw.grab_focus()) and False)

    def entry_text(self):
        return self.entryw.get_text()

    def clear_entry(self):
        self.entryw.set_text("")

    def later(self, fn):
        self.GLib.idle_add(lambda: fn() and False)

    def after(self, ms, fn):
        self.GLib.timeout_add(ms, lambda: fn() and False)

    def quit(self):
        try:
            os.remove(PIDF)
        except OSError:
            pass
        self.Gtk.main_quit()

    def run(self):
        self.Gtk.main()


# ── Tk window (Windows) ───────────────────────────────────────────────────
class TkUI:
    KEY = "#ff00fe"

    def __init__(self, ebin, bash):
        import tkinter as tk
        self.tk = tk
        r = self.root = tk.Tk()
        r.title("Cepro")
        r.overrideredirect(True)
        r.attributes("-topmost", True)
        try:
            r.attributes("-transparentcolor", self.KEY)
            bg = self.KEY
        except tk.TclError:
            bg = "#1b1640"
        sw, sh = r.winfo_screenwidth(), r.winfo_screenheight()
        r.geometry(f"{W}x{H}+{sw - W - 16}+{sh - H - 48}")
        cv = self.cv = tk.Canvas(r, width=W, height=H, bg=bg, highlightthickness=0)
        cv.pack()
        self.entryw = tk.Entry(r, font=("Segoe UI", 11), relief="solid", bd=1)
        self.entryw.bind("<Return>", lambda _e: self.s.submit(self.entryw.get()))
        self.entryw.bind("<Escape>", lambda _e: self.s.hide())
        self.entry_id = None
        cv.bind("<ButtonPress-1>", self.on_press)
        cv.bind("<B1-Motion>", self.on_motion)
        cv.bind("<ButtonRelease-1>", self.on_release)
        cv.bind("<Button-3>", self.menu)
        self.press, self.dragged = None, False
        self.s = Cepro(ebin, bash, self)
        r.after(50, self.tick)
        r.after(1200, lambda: self.s.show(line("hello"), secs=6, mood="happy"))

    def tick(self):
        self.s.advance()
        cv = self.cv
        cv.delete("all")
        for it in self.s.scene():
            k = it[0]
            if k == "poly":
                a = it[3] if len(it) > 3 else 1.0
                if a < 0.15:
                    continue
                st = "" if a > 0.85 else ("gray75" if a > 0.5 else "gray25")
                ol = it[4] if len(it) > 4 and it[4] else ("" if st else it[2])
                cv.create_polygon(*[c for pt in it[1] for c in pt], fill=it[2], outline=ol,
                                  width=it[5] if len(it) > 5 else 1, stipple=st)
            elif k == "line":
                cv.create_line(*[c for pt in it[1] for c in pt], fill=it[2], width=it[3], capstyle="round")
            elif k == "oval":
                pass
            elif k == "rrect":
                x, y, w, h, rr = it[1:6]
                pts = []
                for cx, cy, a0 in ((x + w - rr, y + rr, -90), (x + w - rr, y + h - rr, 0),
                                   (x + rr, y + h - rr, 90), (x + rr, y + rr, 180)):
                    for k2 in range(7):
                        a = math.radians(a0 + k2 * 15)
                        pts += [cx + rr * math.cos(a), cy + rr * math.sin(a)]
                cv.create_polygon(*pts, fill=it[6], outline=it[7], width=2)
            elif k == "label":
                cv.create_text(it[1], it[2], text=it[3], anchor="nw", fill=it[4],
                               font=("Consolas", 10) if it[5] else ("Segoe UI", 10))
            elif k == "text":
                if it[6] > 0.2:
                    cv.create_text(it[1], it[2], text=it[3], anchor="sw", fill=it[4],
                                   font=("Segoe UI", int(it[5]), "bold"))
        if self.s.entry_box:
            x, y, w, h = self.s.entry_box
            self.entry_id = cv.create_window(x, y, window=self.entryw, anchor="nw", width=w, height=h)
        self.root.after(50, self.tick)

    def relayout(self):
        pass

    def on_press(self, ev):
        self.press = (ev.x, ev.y, ev.x_root - self.root.winfo_x(), ev.y_root - self.root.winfo_y())
        self.dragged = False

    def on_motion(self, ev):
        if not self.press:
            return
        x, y, ox, oy = self.press
        if not (SX + 18 <= x <= SX + 148 and SY - 4 <= y <= SY + 300):
            return
        if self.dragged or abs(ev.x - x) + abs(ev.y - y) > 8:
            if not self.dragged:
                self.s.touch()
                self.s.show(line("drag"), secs=2)
            self.dragged = True
            self.root.geometry(f"+{ev.x_root - ox}+{ev.y_root - oy}")

    def on_release(self, ev):
        if self.press and not self.dragged:
            self.s.click(ev.x, ev.y)
        elif self.dragged and self.offscreen():
            self.s.vanish()
        self.press = None

    def screen(self):
        r = self.root
        return (r.winfo_vrootx(), r.winfo_vrooty(), r.winfo_vrootwidth() or r.winfo_screenwidth(),
                r.winfo_vrootheight() or r.winfo_screenheight())

    def offscreen(self):
        sx, sy, sw, sh = self.screen()
        fx, fy = self.root.winfo_x() + SX + 20, self.root.winfo_y() + SY
        ox = max(0, min(fx + 120, sx + sw) - max(fx, sx))
        oy = max(0, min(fy + 300, sy + sh) - max(fy, sy))
        return ox * oy < 120 * 300 * 0.4

    def can_move(self):
        return True

    def teleport_move(self):
        sx, sy, sw, sh = self.screen()
        x = sx + random.randint(0, max(0, sw - W))
        y = sy + random.randint(int(sh * 0.25), max(int(sh * 0.25), sh - H - 48))
        self.root.geometry(f"+{x}+{y}")

    def menu(self, ev):
        m = self.tk.Menu(self.root, tearoff=0)
        m.add_command(label="Ask Cepro something", command=self.s.ask)
        m.add_command(label="Stop talking" if self.s.voice.on else "Talk again", command=self.s.toggle_voice)
        m.add_command(label="Hide until next login", command=self.quit)
        m.add_command(label="Remove Cepro", command=self.s.ask_bye)
        m.tk_popup(ev.x_root, ev.y_root)

    def focus_entry(self):
        self.root.after(80, lambda: (self.root.focus_force(), self.entryw.focus_set()))

    def entry_text(self):
        return self.entryw.get()

    def clear_entry(self):
        self.entryw.delete(0, "end")

    def later(self, fn):
        self.root.after(0, fn)

    def after(self, ms, fn):
        self.root.after(ms, fn)

    def quit(self):
        try:
            os.remove(PIDF)
        except OSError:
            pass
        self.root.destroy()

    def run(self):
        self.root.mainloop()


# ── checks and pictures, for testing without a desktop ───────────────────
def selftest():
    for kind, ls in LINES.items():
        assert ls and all(isinstance(s, str) and s for s in ls), kind
    n = 0
    for act in ACTS:
        for mood in (None, "think", "happy", "sad", "ask", "work"):
            for k in range(60):
                for it in place(figure(act, k * 0.137, mood), SX, SY):
                    if it[0] in ("poly", "line"):
                        for x, y in it[1]:
                            assert math.isfinite(x) and math.isfinite(y)
                            assert -2 <= x <= W + 2 and -2 <= y <= H + 2, (act, mood, x, y)
                            n += 1
    for k in range(21):
        q = k / 20
        for it in place(squash(figure("idle", 1, None), max(0.0, 1 - q), 1 + 0.35 * q) + teleport_fx(q, 1), SX, SY):
            if it[0] == "poly":
                for x, y in it[1]:
                    assert -2 <= x <= W + 2 and -2 <= y <= H + 2, ("fx", q, x, y)
    for text in ("short", "x" * 300, "word " * 80, "a\nb\nc"):
        items, boxes, ebox, rect = bubble(text, [("No", "no"), ("Run it", "run")], True)
        x, y, w, h = rect
        assert y >= 0 and y + h <= SY + 10, (text[:10], rect)
        for bx, by, bw, bh, _k in boxes:
            assert x <= bx and bx + bw <= x + w, "button outside bubble"
    assert wrap("hello there") == ["hello there"]
    print(f"cepro ok ({n} points)")


def picture(path, act="idle", t=1.0, mood=None, text=""):
    import cairo
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H)
    cr = cairo.Context(surf)
    cr.set_source_rgb(*hexrgb("#1b1640"))
    cr.paint()
    if act.startswith("fx"):
        q = float(act[2:])
        items = place(squash(figure("idle", t, None), max(0.0, 1 - q * 1.05), 1 + 0.35 * q) + teleport_fx(q, t), SX, SY)
    else:
        items = place(figure(act, t, mood), SX, SY)
    if text:
        items = bubble(text, [("No", "no"), ("Run it", "run")] if "$ " in text else [], False)[0] + items
    cairo_draw(cr, items)
    surf.write_to_png(path)


def alive(pid):
    if os.name == "nt":
        r = subprocess.run(["tasklist", "/FI", f"PID eq {pid}", "/NH"], capture_output=True, text=True,
                           creationflags=0x08000000)
        return str(pid) in r.stdout and "python" in r.stdout.lower()
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return b"cepro" in f.read()
    except OSError:
        return True


def main():
    args = sys.argv[1:]
    if args[:1] == ["--selftest"]:
        selftest()
        return
    if args[:1] == ["--png"]:
        picture(args[1], *(args[2:3] or ["idle"]), float(args[3]) if len(args) > 3 else 1.0,
                (args[4] or None) if len(args) > 4 else None, args[5] if len(args) > 5 else "")
        return
    ebin = os.environ.get("E_BIN") or shutil.which("e") or "e"
    bash = shutil.which("bash") or "bash"
    while args:
        a = args.pop(0)
        if a == "--e" and args:
            ebin = args.pop(0)
        elif a == "--bash" and args:
            bash = args.pop(0)
    os.makedirs(DATA, exist_ok=True)
    try:
        with open(PIDF) as f:
            old = int(f.read().strip() or 0)
        if old and old != os.getpid() and alive(old):
            print("Cepro is already here.")
            return
    except (OSError, ValueError):
        pass
    with open(PIDF, "w") as f:
        f.write(str(os.getpid()))
    signal.signal(signal.SIGTERM, lambda *_: (os.path.exists(PIDF) and os.remove(PIDF), os._exit(0)))
    if os.name == "nt":
        ui = TkUI(ebin, bash)
    else:
        ui = GtkUI(ebin, bash)
    ui.run()


if __name__ == "__main__":
    main()
