"""Generate the extension icons (16/32/48/128 px) and the store icon.

Usage: python tools/make-icons.py
Draws a terracotta rounded square with a white Hebrew letter Alef.
Rendered at 8x and downsampled for clean edges at small sizes.
"""
from pathlib import Path
import sys

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "icons"
BG = (201, 100, 66, 255)  # #C96442
FG = (255, 255, 255, 255)
FONT_CANDIDATES = [
    r"C:\Windows\Fonts\arialbd.ttf",
    r"C:\Windows\Fonts\segoeuib.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]


def load_font(size: int) -> ImageFont.FreeTypeFont:
    for path in FONT_CANDIDATES:
        if Path(path).exists():
            return ImageFont.truetype(path, size)
    sys.exit("No font with Hebrew glyphs found")


def draw_icon(size: int) -> Image.Image:
    scale = 8
    big = size * scale
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    margin = 0 if size <= 16 else big // 32
    d.rounded_rectangle(
        [margin, margin, big - margin - 1, big - margin - 1],
        radius=int(big * 0.22),
        fill=BG,
    )
    font = load_font(int(big * 0.74))
    d.text((big / 2, big / 2 + big * 0.02), "\u05d0", font=font, fill=FG, anchor="mm")
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    OUT.mkdir(exist_ok=True)
    for size in (16, 32, 48, 128):
        path = OUT / f"icon-{size}.png"
        draw_icon(size).save(path, optimize=True)
        print(f"{path.relative_to(ROOT)} {size}x{size}")


if __name__ == "__main__":
    main()
