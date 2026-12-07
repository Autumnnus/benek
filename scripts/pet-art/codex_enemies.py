"""Turns the enemy strips drawn by Codex (codex-enemies/*.png, magenta background, 4 move frames + 1 hit frame)
into what the app uses: removes the background, splits the frames, scales each enemy to its in-game size
and writes it as a transparent strip with equal cells.

Usage: python3 scripts/pet-art/codex_enemies.py
Output: codex-enemies/processed/<name>.png + enemies.json, preview: enemies-ready.png
Size is set from the "normal" stance frame (frame 2); jumping or wing spread does not shrink it.
"""
import json, os, sys
from collections import deque
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(HERE, 'codex-enemies')
OUT = os.path.join(SOURCE, 'processed')
sys.path.insert(0, HERE)

# name: (title, pixel height of the stance frame, on the ground?). Frames are drawn 1:1 on screen (1 pixel = 1 point),
# so thin pixels do not blur. The built-in pets are ~42 points tall.
ENEMIES = {
    'slime': ('Slime', 33, True),
    'skeleton': ('Skeleton', 51, True),
    'bat': ('Bat', 30, False),
    'shade': ('Shade', 48, False),
    'bug': ('Bug', 27, True),
    'boss': ('Boss', 60, True),
}
POINTS_PER_PIXEL = 1


def cut_background(img):
    """Starting from the edges, removes pixels close to the background color (leaves similar colors inside the character alone),
    then cleans up magenta bleeding into the outline."""
    img = img.convert('RGBA')
    w, h = img.size
    px = img.load()
    key = px[2, 2][:3]
    def near(c, limit): return abs(c[0] - key[0]) + abs(c[1] - key[1]) + abs(c[2] - key[2]) < limit
    seen = bytearray(w * h)
    queue = deque()
    for x in range(w):
        queue.append((x, 0)); queue.append((x, h - 1))
    for y in range(h):
        queue.append((0, y)); queue.append((w - 1, y))
    while queue:
        x, y = queue.popleft()
        if x < 0 or y < 0 or x >= w or y >= h or seen[y * w + x]:
            continue
        seen[y * w + x] = 1
        if not near(px[x, y], 150):
            continue
        px[x, y] = (0, 0, 0, 0)
        queue.extend(((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)))
    # Magenta pockets left inside (such as between the legs) and bleed
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a and near((r, g, b), 90):
                px[x, y] = (0, 0, 0, 0)
    return img


def split_frames(img, want=5):
    w, h = img.size
    alpha = img.split()[3]
    filled = [alpha.crop((x, 0, x + 1, h)).getbbox() is not None for x in range(w)]
    runs, start = [], None
    for x, on in enumerate(filled + [False]):
        if on and start is None: start = x
        if not on and start is not None:
            runs.append([start, x]); start = None
    runs = [r for r in runs if r[1] - r[0] > w * 0.01]
    while len(runs) > want:
        gaps = [runs[i + 1][0] - runs[i][1] for i in range(len(runs) - 1)]
        i = gaps.index(min(gaps))
        runs[i][1] = runs[i + 1][1]; del runs[i + 1]
    return [img.crop((a, 0, b, h)) for a, b in runs]


def harden(img):
    """Sharpens the edges blurred by downscaling: a pixel is either filled or empty."""
    px = img.load()
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, 255) if a > 120 else (0, 0, 0, 0)
    return img


def process(name):
    title, height, grounded = ENEMIES[name]
    frames = split_frames(cut_background(Image.open(os.path.join(SOURCE, name + '.png'))))
    boxes = [f.split()[3].getbbox() for f in frames]
    # Scale: the height of the stance frame (frame 2) itself.
    stand = boxes[1]
    scale = height / (stand[3] - stand[1])
    # Shared ground line: for grounded enemies the base of the stance frame; for flying ones the vertical position is kept as is.
    top = min(b[1] for b in boxes)
    bottom = stand[3] if grounded else max(b[3] for b in boxes)
    bottom = max(bottom, max(b[3] for b in boxes)) if not grounded else bottom
    cell_h = round((max(bottom, max(b[3] for b in boxes)) - top) * scale) + 2
    cell_w = max(round((b[2] - b[0]) * scale) for b in boxes) + 4
    sheet = Image.new('RGBA', (cell_w * len(frames), cell_h), (0, 0, 0, 0))
    foot = round((max(b[3] for b in boxes) - bottom) * scale) + 1     # between the bottom of the cell and the ground line
    for i, (frame, box) in enumerate(zip(frames, boxes)):
        crop = frame.crop(box)
        small = harden(crop.resize((max(1, round(crop.width * scale)), max(1, round(crop.height * scale))), Image.BOX))
        x = i * cell_w + (cell_w - small.width) // 2
        y = cell_h - foot - round((bottom - box[3]) * scale) - small.height
        sheet.alpha_composite(small, (x, max(0, y)))
    os.makedirs(OUT, exist_ok=True)
    sheet.save(os.path.join(OUT, name + '.png'))
    return dict(name=name, title=title, frameWidth=cell_w, frameHeight=cell_h, moveFrames=len(frames) - 1, hitFrame=len(frames) - 1,
                footInset=foot, pointsPerPixel=POINTS_PER_PIXEL, flies=not grounded), sheet


if __name__ == '__main__':
    import cat, bunny, penguin
    def grid_sprite(grid, palette, scale):
        w, h = max(len(r) for r in grid), len(grid)
        img = Image.new('RGBA', (w * scale, h * scale), (0, 0, 0, 0))
        d = ImageDraw.Draw(img)
        for y, row in enumerate(grid):
            for x, ch in enumerate(row):
                if ch in palette:
                    d.rectangle([x * scale, y * scale, (x + 1) * scale - 1, (y + 1) * scale - 1], fill=tuple(int(v * 255) for v in palette[ch]) + (255,))
        return img

    manifest, sheets = [], {}
    for name in ENEMIES:
        info, sheet = process(name)
        manifest.append(info); sheets[name] = (info, sheet)
        print(f"{name}: kare {info['frameWidth']}×{info['frameHeight']}, ekranda ~{round(ENEMIES[name][1] * POINTS_PER_PIXEL)} nokta boy")
    json.dump(manifest, open(os.path.join(OUT, 'enemies.json'), 'w'), ensure_ascii=False, indent=2)

    font = ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc', 22)
    big = 3
    row_h = max(info['frameHeight'] for info, _ in sheets.values()) * big + 30
    width = 110 + max(s.width for _, s in sheets.values()) * big + 30
    preview = Image.new('RGBA', (width, 20 + len(sheets) * row_h + 250), (58, 60, 68, 255))
    d = ImageDraw.Draw(preview)
    for r, (name, (info, sheet)) in enumerate(sheets.items()):
        top = 20 + r * row_h
        d.text((12, top + row_h // 2 - 12), info['title'], fill=(240, 240, 244), font=font)
        ground = top + row_h - 10
        d.line([(110, ground - info['footInset'] * big), (width - 20, ground - info['footInset'] * big)], fill=(96, 98, 108), width=2)
        img = sheet.resize((sheet.width * big, sheet.height * big), Image.NEAREST)
        preview.alpha_composite(img, (110, ground - img.height))
    top = 20 + len(sheets) * row_h + 6
    d.text((14, top), 'At on-screen size, next to the pets', fill=(240, 240, 244), font=font)
    for band, color in enumerate([(232, 232, 236, 255), (30, 32, 40, 255)]):
        y0 = top + 36 + band * 100
        d.rectangle([14, y0, width - 14, y0 + 92], fill=color)
        ground = y0 + 82
        x = 30
        for grid, palette in [(cat.A['sit'][0], cat.P), (bunny.A['sit'][0], bunny.P), (penguin.A['idle'][0], penguin.P)]:
            img = grid_sprite(grid, palette, 3); preview.alpha_composite(img, (x, ground - img.height)); x += img.width + 26
        x += 20
        for name, (info, sheet) in sheets.items():
            frame = sheet.crop((info['frameWidth'], 0, info['frameWidth'] * 2, info['frameHeight']))
            size = (round(frame.width * POINTS_PER_PIXEL), round(frame.height * POINTS_PER_PIXEL))
            img = frame.resize(size, Image.LANCZOS)
            lift = 0 if not info['flies'] else 18
            preview.alpha_composite(img, (x, ground - img.height + round(info['footInset'] * POINTS_PER_PIXEL) - lift)); x += img.width + 22
    out = os.path.join(HERE, 'enemies-ready.png')
    preview.convert('RGB').save(out)
    print(out)
