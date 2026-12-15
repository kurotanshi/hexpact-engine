"""Pillow sprite conversion. Run without arguments for the self-check.

python3 tools/pixelize.py small themes/demo/art/sprites/raw/earth_1_front.png themes/demo/art/sprites/earth_1_front.png
python3 tools/pixelize.py tiny themes/demo/art/ui/guide_tip.png themes/demo/art/sprites/guide_tip.png
"""
import argparse
from pathlib import Path

from PIL import Image, ImageChops, ImageColor, ImageFilter, ImageOps

if __package__:
    from . import theme_pack
else:
    import theme_pack

PACK, ARGS = theme_pack.selected()
INK = ImageColor.getcolor("#" + theme_pack.content(PACK, "theme.json")["colors"]["ink"].lstrip("#"), "RGBA")
# Height and opaque palette budget, both including the outline (§3.1).
SIZES = {"tiny": (22, 11), "small": (32, 13), "normal": (42, 16), "master": (44, 16),
         "large": (56, 19), "huge": (68, 20)}


def pixelize(source: Image.Image, size: str) -> Image.Image:
    height, colors = SIZES[size]
    rgb = source.convert("RGB")
    if source.mode == "RGBA" and source.getchannel("A").getextrema()[0] < 255:
        # Cut-out art already carries its own matte.
        mask = source.getchannel("A").point(lambda v: 255 if v >= 128 else 0)
    else:
        background = Image.new("RGB", rgb.size, rgb.getpixel((0, 0)))
        r, g, b = ImageChops.difference(rgb, background).split()
        distance = ImageChops.lighter(r, ImageChops.lighter(g, b))
        mask = distance.point(lambda v: 255 if v > 12 else 0)
    mask = mask.filter(ImageFilter.MedianFilter(3))
    box = mask.getbbox()
    if not box:
        raise ValueError("No foreground on the flat background")
    rgb.putalpha(mask)
    subject = rgb.crop(box)

    # Filter in premultiplied alpha before sampling the pixel grid.
    h = height - 2
    w = max(1, round(subject.width * h / subject.height))
    filtered = subject.resize((3 * w, 3 * h), Image.Resampling.BOX)
    body = filtered.resize((w, h), Image.Resampling.NEAREST)
    alpha = body.getchannel("A").point(lambda v: 255 if v >= 128 else 0)
    # Thin extremities may fall between sample centers.
    bounds = alpha.getbbox()
    if not bounds:
        raise ValueError("Foreground too thin for target size")
    body = body.crop(bounds).resize((w, h), Image.Resampling.NEAREST)
    alpha = alpha.crop(bounds).resize((w, h), Image.Resampling.NEAREST)

    # Train only on visible pixels so the matte never costs a palette entry.
    pixels = [p[:3] for p, a in zip(body.getdata(), alpha.getdata()) if a]
    strip = Image.new("RGB", (len(pixels), 1))
    strip.putdata(pixels)
    palette = strip.quantize(colors - 1, Image.Quantize.MAXCOVERAGE, kmeans=1)
    painted = body.convert("RGB").quantize(palette=palette, dither=Image.Dither.NONE)
    silhouette = ImageOps.expand(alpha, 1).filter(ImageFilter.MaxFilter(3))
    result = Image.new("RGBA", silhouette.size)
    result.paste(INK, mask=silhouette)
    result.paste(painted.convert("RGB"), (1, 1), alpha)
    return result


def self_check() -> None:
    source = Image.new("RGB", (120, 160), "white")
    for x in range(20, 100):
        source.paste((2 * x, 90, 30), (x, 20, x + 1, 140))
    for size, (height, budget) in SIZES.items():
        sprite = pixelize(source, size)
        assert sprite.tobytes() == pixelize(source, size).tobytes()
        assert sprite.size == (round((height - 2) * 2 / 3) + 2, height)
        assert len({p for p in sprite.getdata() if p[3]}) <= budget
        top = sprite.crop((0, 0, sprite.width, 1))
        assert {p for p in top.getdata() if p[3]} == {INK}
        assert sprite.getpixel((sprite.width // 2, 1)) != INK
    source.paste("white", (20, 20, 55, 70))
    sprite = pixelize(source, "small")
    assert sprite.getpixel((0, 0))[3] == 0
    assert set(sprite.getchannel("A").getdata()) == {0, 255}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("size", nargs="?", choices=SIZES)
    parser.add_argument("source", nargs="?", type=Path)
    parser.add_argument("output", nargs="?", type=Path)
    args = parser.parse_args(ARGS)
    if not args.size:
        self_check()
    elif not args.output:
        parser.error("expected size, source and output")
    else:
        with Image.open(args.source) as original:
            pixelize(original, args.size).save(args.output, "PNG")
