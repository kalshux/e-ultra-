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


def hair_spikes():
    tips = [(80, 0), (62, 6), (98, 8), (46, 20), (114, 18), (34, 40), (126, 38), (40, 62), (122, 60),
            (54, 30), (106, 28), (71, 14), (90, 12)]
    out = []
    shades = ["blue", "vio", "blue2", "vio2", "blue3"]
    for i, (tx, ty) in enumerate(tips):
        a = math.atan2(ty - 58, tx - 80)
        b1 = (80 + 20 * math.cos(a - 0.45), 58 + 20 * math.sin(a - 0.45))
        b2 = (80 + 20 * math.cos(a + 0.45), 58 + 20 * math.sin(a + 0.45))
        out.append(([b1, (tx, ty), b2], shades[i % len(shades)]))
    out.append(([(60, 50), (80, 36), (100, 50), (96, 60), (64, 60)], "vio"))
    return out


HAIR = hair_spikes()
HEAD = [
    ([(62, 46), (80, 40), (98, 46), (96, 54), (64, 54)], "pur"),
    ([(64, 52), (96, 52), (98, 66), (80, 72), (62, 66)], "white"),
    ([(64, 68), (80, 74), (96, 68), (92, 84), (80, 91), (68, 84)], "teal"),
    ([(80, 74), (96, 68), (92, 84), (80, 91)], "teal2"),
]
NECK = [([(74, 88), (86, 88), (88, 102), (72, 102)], "pur2")]


def side(pts_colors_left, right_colors):
    out = []
    for (pts, c), rc in zip(pts_colors_left, right_colors):
        out.append((pts, c))
        out.append((mirror(pts), rc))
    return out


TORSO = side([
    ([(50, 104), (80, 108), (80, 150), (58, 146), (52, 128)], "pur"),
    ([(56, 100), (74, 98), (66, 112)], "white"),
    ([(60, 146), (80, 150), (80, 178), (64, 172)], "vio2"),
    ([(62, 172), (80, 178), (80, 200), (60, 190)], "pur2"),
], ["blue", "white", "blue2", "blue3"]) + [
    ([(66, 118), (80, 124), (94, 118), (80, 140)], "white"),
    ([(70, 180), (90, 180), (80, 198)], "blue2"),
]

ARM_L = [
    ([(40, 120), (54, 120), (52, 160), (40, 158)], "pur"),
    ([(39, 158), (52, 160), (50, 196), (40, 196)], "pur2"),
    ([(39, 140), (26, 172), (39, 178)], "white"),
    ([(40, 196), (52, 196), (54, 208), (48, 216), (42, 212), (38, 204)], "vio"),
    ([(42, 210), (40, 222), (45, 213)], "vio2"),
    ([(47, 214), (48, 226), (50, 214)], "vio2"),
    ([(51, 210), (55, 220), (53, 208)], "vio2"),
    ([(36, 104), (56, 98), (60, 114), (46, 124), (34, 116)], "white"),
    ([(46, 124), (60, 114), (56, 126)], "white2"),
]
ARM_R = [(mirror(p), {"pur": "blue", "pur2": "blue3", "white": "blue2", "vio": "blue2",
                      "vio2": "blue3", "white2": "blue"}[c]) for p, c in ARM_L]
ARM_R[-2] = (mirror(ARM_L[-2][0]), "white")
ARM_R[-1] = (mirror(ARM_L[-1][0]), "white2")

LEG_L = [
    ([(60, 190), (70, 195), (62, 226)], "white"),
    ([(70, 195), (80, 198), (76, 240), (62, 238), (62, 226)], "pur2"),
    ([(62, 238), (76, 240), (74, 280), (64, 280)], "pur"),
    ([(62, 246), (48, 256), (54, 292), (60, 268)], "white"),
    ([(60, 280), (76, 280), (80, 292), (56, 294)], "pur2"),
]
LEG_R = [(mirror(p), c) for p, c in [
    ([(60, 190), (70, 195), (62, 226)], "blue2"),
    ([(70, 195), (80, 198), (76, 240), (62, 238), (62, 226)], "blue"),
    ([(62, 238), (76, 240), (74, 280), (64, 280)], "blue3"),
    ([(62, 246), (48, 256), (54, 292), (60, 268)], "blue2"),
    ([(60, 280), (76, 280), (80, 292), (56, 294)], "pur"),
]]

SHOULDER_L, SHOULDER_R = (48, 112), (112, 112)
HAND_L, HAND_R = (46, 208), (114, 208)
NECKP = (80, 98)

# ── his picture, cut into parts that move ────────────────────────────────
HERE = os.path.dirname(os.path.abspath(__file__))
PHOTO = os.path.join(HERE, "cepro.png")


def P(x, y):
    """A point on the original picture, in his 160x300 space."""
    return (16 + (x - 217) * 0.3, 3 + (y - 96) * 0.3)


PHOTO_PARTS = {
    "arm_l": ([P(*q) for q in ((305, 390), (292, 333), (275, 400), (248, 470), (245, 560), (220, 600), (213, 685),
                                (272, 685), (292, 640), (292, 580), (312, 545), (337, 500), (352, 440), (347, 400))],
              P(335, 405)),
    "arm_r": ([P(*q) for q in ((555, 395), (600, 385), (615, 430), (648, 440), (648, 520), (622, 570), (627, 620),
                                (612, 712), (556, 715), (546, 660), (568, 600), (563, 520), (548, 440))],
              P(580, 400)),
    "head": ([P(*q) for q in ((292, 165), (350, 96), (470, 92), (548, 128), (548, 215), (526, 265), (522, 300),
                               (497, 318), (456, 316), (428, 316), (398, 302), (370, 300), (352, 276), (326, 256),
                               (296, 215))],
             P(440, 305)),
}
PHOTO_RIG = (P(580, 400), P(585, 700))
PHOTO_EYES = [[P(410, 251), P(431, 253), P(431, 264), P(411, 263)],
              [P(447, 240), P(470, 237), P(470, 253), P(448, 256)]]
MASK = "#d6e8ee"
_photo = {}


def photo_ok():
    if "ok" not in _photo:
        try:
            import cairo
            _photo["img"] = cairo.ImageSurface.create_from_png(PHOTO)
            _photo["ok"] = True
        except (ImportError, OSError, MemoryError, Exception):  # cairo raises its own errors
            _photo["ok"] = False
    return _photo["ok"]


def figure_photo(act, t, mood):
    """His picture, moved part by part."""
    p = pose(act, t, mood, PHOTO_RIG)
    dx, up = p["dx"], p["bob"]
    items = [("oval", 80, 296, 46, 6, "#000000", 0.25),
             ("sprite", "base", dx, up, 0.0, (0, 0), 1.0, 1.0),
             ("sprite", "arm_l", dx, up, p["al"] * 0.8, PHOTO_PARTS["arm_l"][1], 1.0, 1.0),
             ("sprite", "arm_r", dx, up, p["ar"] * 0.8, PHOTO_PARTS["arm_r"][1], 1.0, 1.0),
             ("sprite", "head", dx, up, p["head"], PHOTO_PARTS["head"][1], 1.0, 1.0)]
    nx, ny = PHOTO_PARTS["head"][1]

    def hd(pts):
        return [(x + dx, y + up) for x, y in rot(pts, nx, ny, p["head"])]
    e = p["eyes"]
    if e != "open":
        for k, eye in enumerate(PHOTO_EYES):
            items.append(("poly", hd(eye), MASK))
            cx = sum(x for x, _ in eye) / 4
            cy = sum(y for _, y in eye) / 4
            sgn = -1 if k == 0 else 1
            if e in ("blink", "closed"):
                items.append(("line", hd([(cx - 4, cy), (cx + 4, cy)]), C["dark"], 1.6))
            elif e == "happy":
                items.append(("line", hd([(cx - 4, cy + 1.5), (cx, cy - 1.5), (cx + 4, cy + 1.5)]), C["dark"], 1.6))
            elif e == "sad":
                items.append(("line", hd([(cx - 4, cy - 1.5 * sgn), (cx + 4, cy + 1.5 * sgn)]), C["dark"], 1.6))
            elif e == "dots":
                items.append(("poly", hd([(cx - 1.2, cy - 1.2), (cx + 1.2, cy - 1.2), (cx + 1.2, cy + 1.2),
                                          (cx - 1.2, cy + 1.2)]), C["dark"]))
    if p["ball"]:
        bx, by, spin = p["ball"]
        if act != "ball":
            bx, by = bx + dx, by + up
        ring = [(bx + 9 * math.cos(spin + k * math.pi / 4), by + 9 * math.sin(spin + k * math.pi / 4))
                for k in range(8)]
        items.append(("poly", ring, C["ball"]))
        items.append(("poly", ring[0:3] + [(bx, by)], C["ball2"]))
        items.append(("line", [ring[0], ring[4]], C["ball2"], 1.5))
        items.append(("line", [ring[2], ring[6]], C["ball2"], 1.5))
    if p["z"]:
        for k in range(3):
            ph = (t * 0.5 + k / 3) % 1.0
            items.append(("text", 108 + ph * 30, 40 - ph * 40, "z", C["vio"], 10 + ph * 10, 1 - ph))
    return items


def body(act, t, mood):
    """His picture where it can be drawn, his drawn shape where it can't (Windows)."""
    if os.name != "nt" and not os.environ.get("E_CEPRO_SHAPES") and photo_ok():
        return figure_photo(act, t, mood)
    return figure(act, t, mood)


def sprite_points(it):
    """Where a part's outline ends up, for checks."""
    _k, part, ox, oy, ang, (px, py), sx, sy = it[:8]
    pts = [(16, 3), (144, 3), (144, 296), (16, 296)] if part == "base" else PHOTO_PARTS[part][0]
    out = []
    for x, y in rot(pts, px, py, ang):
        out.append((ox + 80 + (x - 80) * sx, oy + 296 - (296 - y) * sy))
    return out


ACTS = ["idle", "ball", "shoot", "spin", "wave", "dance", "jump", "look", "stretch", "sleep"]


def pose(act, t, mood, rig=None):
    """Angles and offsets for one moment of an activity."""
    SHOULDER_R, HAND_R = rig or (globals()["SHOULDER_R"], globals()["HAND_R"])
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


def figure(act, t, mood):
    """His body as a list of draw items, in his own 160x300 space."""
    p = pose(act, t, mood)
    items = []
    up = p["bob"]

    def add(polys, f):
        for pts, c in polys:
            items.append(("poly", f(pts), C[c]))

    def body(pts):
        return [(x + p["dx"], y + up) for x, y in pts]

    def headf(pts):
        return body(rot(pts, *NECKP, p["head"]))

    items.append(("oval", 80, 296, 46, 6, "#000000", 0.25))
    add(LEG_L, lambda q: [(x + p["dx"] * 0.3, y) for x, y in q])
    add(LEG_R, lambda q: [(x + p["dx"] * 0.3, y) for x, y in q])
    behind = p["ball"] and act == "ball"
    add(TORSO, body)
    add(NECK, body)
    add(ARM_L, lambda q: body(rot(q, *SHOULDER_L, p["al"])))
    add(ARM_R, lambda q: body(rot(q, *SHOULDER_R, p["ar"])))
    glow = mood in ("think", "work")
    for pts, c in HAIR:
        cc = C[c]
        if glow and int(t * 6 + pts[1][0]) % 3 == 0:
            cc = C["glow"]
        items.append(("poly", headf(pts), cc))
    add(HEAD, headf)
    # eyes
    lk = p["look"]
    for ex, sgn in ((71, -1), (89, 1)):
        e = p["eyes"]
        if e in ("open", "blink"):
            h = 0.6 if e == "blink" else 1.0
            sock = [(ex - 6, 58), (ex + 6, 60), (ex + 5, 58 + 6 * h), (ex - 5, 58 + 5 * h)]
            if sgn > 0:
                sock = [(2 * ex - x, y) for x, y in sock]
            items.append(("poly", headf(sock), C["dark"]))
            if e == "open":
                items.append(("poly", headf([(ex - 2 + lk, 60), (ex + 2 + lk, 60), (ex + lk, 63)]), C["glow"]))
        elif e == "happy":
            items.append(("line", headf([(ex - 5, 62), (ex, 57), (ex + 5, 62)]), C["dark"], 2.5))
        elif e == "sad":
            items.append(("line", headf([(ex - 5, 58 + 2 * sgn), (ex + 5, 58 - 2 * sgn)]), C["dark"], 2.5))
            items.append(("poly", headf([(ex - 4, 61), (ex + 4, 61), (ex, 64)]), C["dark"]))
        elif e == "closed":
            items.append(("line", headf([(ex - 5, 61), (ex + 5, 61)]), C["dark"], 2.5))
        elif e == "dots":
            items.append(("poly", headf([(ex - 2, 59), (ex + 2, 59), (ex + 2, 63), (ex - 2, 63)]), C["dark"]))
    if p["ball"]:
        bx, by, spin = p["ball"]
        if not behind:
            bx, by = bx + p["dx"], by + up
        ring = [(bx + 11 * math.cos(spin + k * math.pi / 4), by + 11 * math.sin(spin + k * math.pi / 4))
                for k in range(8)]
        items.append(("poly", ring, C["ball"]))
        items.append(("poly", ring[0:3] + [(bx, by)], C["ball2"]))
        items.append(("line", [ring[0], ring[4]], C["ball2"], 1.5))
        items.append(("line", [ring[2], ring[6]], C["ball2"], 1.5))
    if p["z"]:
        for k in range(3):
            ph = (t * 0.5 + k / 3) % 1.0
            items.append(("text", 108 + ph * 30, 40 - ph * 40, "z", C["vio"], 10 + ph * 10, 1 - ph))
    return items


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
        elif k == "sprite":
            out.append(it[:6] + (it[6] * max(sx, 0.0), it[7] * sy) + it[8:])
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
        elif k == "sprite":
            out.append(it[:2] + (it[2] + ox, it[3] + oy) + it[4:])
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
        fig = body(self.act if not self.mood else "idle", t, self.mood)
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


def cairo_sprite(cr, it):
    _k, part, ox, oy, ang, (px, py), sx, sy = it[:8]
    if sx <= 0.01 or not photo_ok():
        return
    cr.save()
    cr.translate(ox, oy)
    cr.translate(80, 296)
    cr.scale(sx, sy)
    cr.translate(-80, -296)
    cr.translate(px, py)
    cr.rotate(ang)
    cr.translate(-px, -py)
    if part == "base":
        import cairo
        cr.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
        cr.rectangle(-60, -60, 280, 420)
        for pts, _pv in PHOTO_PARTS.values():
            cr.move_to(*pts[0])
            for q in pts[1:]:
                cr.line_to(*q)
            cr.close_path()
    else:
        pts = PHOTO_PARTS[part][0]
        cr.move_to(*pts[0])
        for q in pts[1:]:
            cr.line_to(*q)
        cr.close_path()
    cr.clip()
    cr.translate(16, 3)
    cr.scale(0.5, 0.5)
    cr.set_source_surface(_photo["img"], 0, 0)
    cr.paint()
    cr.restore()


def cairo_draw(cr, items):
    import cairo
    for it in items:
        k = it[0]
        if k == "sprite":
            cairo_sprite(cr, it)
            continue
        if k == "poly":
            a = it[3] if len(it) > 3 else 1.0
            if a <= 0.01:
                continue
            cr.set_source_rgba(*hexrgb(it[2]), a)
            cr.move_to(*it[1][0])
            for pt in it[1][1:]:
                cr.line_to(*pt)
            cr.close_path()
            if a < 1.0:
                cr.fill()
                continue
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
                cv.create_polygon(*[c for pt in it[1] for c in pt], fill=it[2], outline="" if st else it[2],
                                  stipple=st)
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
    if photo_ok():
        for act in ACTS:
            for mood in (None, "think", "happy", "sad", "ask"):
                for k in range(60):
                    for it in place(figure_photo(act, k * 0.137, mood), SX, SY):
                        pts = sprite_points(it) if it[0] == "sprite" else it[1] if it[0] in ("poly", "line") else []
                        for x, y in pts:
                            assert -2 <= x <= W + 2 and -2 <= y <= H + 2, ("photo", act, mood, it[1], x, y)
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
        items = place(squash(body("idle", t, None), max(0.0, 1 - q * 1.05), 1 + 0.35 * q) + teleport_fx(q, t), SX, SY)
    else:
        items = place(body(act, t, mood), SX, SY)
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
