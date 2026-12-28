"""Draws the MediSlot mark into every icon the two apps need. Needs Pillow.

    python tool/make_icons.py
"""
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
CANVAS, CARD, OPEN, LIP = "#f1f7fa", "#105b7b", "#f5b57c", "#102f3e"


def mark(size: int, background: str | None, scale: float) -> Image.Image:
    """scale is the share of the icon taken by the mark."""
    big = size * 4
    image = Image.new("RGBA", (big, big), background or (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    unit, edge = big * scale / 40, big * (1 - scale) / 2

    def box(draw, left, top, right, bottom, radius, colour):
        draw.rounded_rectangle([edge + v * unit for v in (left, top, right, bottom)], radius * unit, colour)

    box(draw, 8, 4, 32, 32, 4, CARD)
    box(draw, 13, 9.5, 27, 13, 1.75, OPEN)
    pocket = Image.new("L", (big, big), 0)
    cut = ImageDraw.Draw(pocket)
    box(cut, 3, 18, 37, 36, 5, 255)
    cut.ellipse([edge + v * unit for v in (14.5, 12.5, 25.5, 23.5)], 0)
    image.paste(LIP, (0, 0), pocket)
    return image.resize((size, size), Image.LANCZOS)


def save(image: Image.Image, path: Path, flat: bool = False) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    (image.convert("RGB") if flat else image).save(path)


for app in ("patient", "backoffice"):
    web = ROOT / "apps" / app / "web"
    save(mark(48, None, 1), web / "favicon.png")
    for size in (192, 512):
        save(mark(size, CANVAS, .72), web / "icons" / f"Icon-{size}.png")
        save(mark(size, CANVAS, .56), web / "icons" / f"Icon-maskable-{size}.png")

android = ROOT / "apps/patient/android/app/src/main/res"
for name, size in dict(mdpi=48, hdpi=72, xhdpi=96, xxhdpi=144, xxxhdpi=192).items():
    save(mark(size, CANVAS, .72), android / f"mipmap-{name}" / "ic_launcher.png")
for path in (ROOT / "apps/patient/ios/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"):
    save(mark(Image.open(path).width, CANVAS, .72), path, flat=True)
