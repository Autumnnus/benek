#!/usr/bin/env python3
"""Produces real notch images for the "scene" in the onboarding tour.

Takes the app's own preview output (--render-previews) in every language, cuts the notch out of the
background and writes it as Benek/Resources/OnboardingShots/onbshot-<name>_<language>.png.
Re-run when the notch's look or the language list changes (needs Pillow):

    ./scripts/run.sh            # build the current version first
    python3 scripts/onboarding-shots.py
"""
import json, statistics, subprocess, sys, tempfile
from collections import deque
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
BINARY = ROOT / "build.noindex/Build/Products/Release/Benek.app/Contents/MacOS/Benek"
OUT = ROOT / "Benek/Resources/OnboardingShots"
# preview name -> name in the tour
SHOTS = {
    "01-idle": "idle", "20-open-home-event": "open-home",
    "23-open-notifications": "tab-notifications", "26-open-clipboard": "tab-clipboard", "27-open-notes": "tab-notes",
    "09-open-shelf": "tab-shelf", "19-open-calendar": "tab-calendar", "10-open-timer": "tab-timer",
    "31-open-system": "tab-system", "35-open-ai": "tab-ai",
    "02-media-compact": "media", "04-hud-volume": "volume", "05-charging": "battery", "06-airpods": "bluetooth",
    "70-meeting-zoom": "call", "28-download": "download", "30-screenshot": "screenshot", "38-agent-approval": "approval",
}


def cut(source: Path, target: Path) -> None:
    """Finds the black island at the top center and makes everything outside it transparent."""
    image = Image.open(source).convert("RGB")
    width, height = image.size
    pixels = image.load()
    dark = lambda x, y: max(pixels[x, y]) < 14
    seen = bytearray(width * height)
    queue = deque()
    for x in range(width // 2 - 40, width // 2 + 40):
        if dark(x, 3):
            queue.append((x, 3)); seen[3 * width + x] = 1
    while queue:
        x, y = queue.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            a, b = x + dx, y + dy
            if 0 <= a < width and 0 <= b < height and not seen[b * width + a] and dark(a, b):
                seen[b * width + a] = 1; queue.append((a, b))
    spans = {}
    for y in range(height):
        row = seen[y * width:(y + 1) * width]
        first = row.find(1)
        if first >= 0:
            spans[y] = [first, row.rfind(1)]
    if not spans:
        raise SystemExit(f"{source.name}: island not found")
    bottom = max(spans) + 1
    middle = [y for y in spans if bottom * 0.35 < y < bottom * 0.65]
    left = int(statistics.median(spans[y][0] for y in middle))
    right = int(statistics.median(spans[y][1] for y in middle))
    corner = min(60, int(bottom * 0.4))
    # If content (e.g. album-art light) brightens the edge, the row stays short; on the straight part, extend it to the body width.
    for y, span in spans.items():
        if y < bottom - corner:
            span[0] = min(span[0], left); span[1] = max(span[1], right)
    rgba = image.convert("RGBA")
    source_pixels = rgba.load()
    result = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    result_pixels = result.load()
    for y, (a, b) in spans.items():
        for x in range(a, b + 1):
            result_pixels[x, y] = source_pixels[x, y]
    x0 = min(a for a, _ in spans.values()); x1 = max(b for _, b in spans.values())
    result.crop((x0, 0, x1 + 1, bottom)).save(target, optimize=True)


def main() -> None:
    if not BINARY.exists():
        raise SystemExit("Build first: ./scripts/run.sh")
    catalog = json.loads((ROOT / "Benek/Localizable.xcstrings").read_text())
    languages = sorted({catalog["sourceLanguage"]} | {l for v in catalog["strings"].values() for l in v.get("localizations", {})})
    OUT.mkdir(parents=True, exist_ok=True)
    written = set()
    for language in languages:
        with tempfile.TemporaryDirectory() as temp:
            # -AppleLanguages must come before the debug flag.
            # The cut looks for a black notch: draw in black even if another material is selected on this Mac.
            subprocess.run([str(BINARY), "-AppleLanguages", f"({language})", "-material", "black", "--render-previews", temp],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
            for preview, name in SHOTS.items():
                source = Path(temp) / f"{preview}.png"
                if not source.exists():
                    raise SystemExit(f"{language}: {preview}.png was not produced")
                target = OUT / f"onbshot-{name}_{language}.png"
                cut(source, target)
                written.add(target.name)
        print(f"{language}: {len(SHOTS)} images")
    # Old ones are deleted only after all have been produced successfully (languages or scenes that no longer exist).
    for old in OUT.glob("onbshot-*.png"):
        if old.name not in written:
            old.unlink()


if __name__ == "__main__":
    sys.exit(main())
