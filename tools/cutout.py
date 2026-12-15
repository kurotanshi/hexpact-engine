"""Prepare solid-background illustrations. Requires Pillow and NumPy.

python3 tools/cutout.py sprite input.png earth_1.png
python3 tools/cutout.py portrait input.png master_00.png
python3 tools/cutout.py tile input.png terrain_plain.png --cliff 0.15

For tiles, measure the vertical cliff as a fraction of the cropped block height.
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


def cutout(source: Image.Image, tolerance: int = 16,
           keep: tuple[tuple[int, int], ...] = ()) -> Image.Image:
    """Key the flat color sampled at the upper left, including enclosed gaps."""
    rgb = np.asarray(source.convert("RGB"), dtype=np.int16)
    key = np.median(rgb[:16, :16], axis=(0, 1))
    distance = np.max(np.abs(rgb - key), axis=2)
    mask = Image.fromarray((distance > tolerance).astype("uint8") * 255)
    # Remove isolated flecks and pull the matte inside the ink outline.
    mask = mask.filter(ImageFilter.MedianFilter(3)).filter(ImageFilter.MinFilter(3))
    # Restore enclosed ivory regions that match the background color.
    for point in keep:
        ImageDraw.floodfill(mask, point, 255)
    box = mask.getbbox()
    if box is None:
        raise ValueError("No foreground found")
    result = source.convert("RGB")
    result.putalpha(mask)
    return result.crop(box)


def tile(block: Image.Image, cliff: float) -> Image.Image:
    """Normalize each vertical strip to the pointy hex and 24 px wall."""
    if not 0 < cliff < 1:
        raise ValueError("Expected a cliff fraction between zero and one")
    pixels = np.asarray(block)
    solid = pixels[:, :, 3] > 0
    # Sample away from the two ragged outermost columns.
    x = (np.arange(96 * 8) + 0.5) / 8
    u = np.rint(0.006 * block.width + x / 96 * (block.width * 0.988 - 1)).astype(int)
    top = solid.argmax(axis=0)[u] + 5
    bottom = block.height - 6 - solid[::-1].argmax(axis=0)[u]
    lip = bottom - block.height * cliff
    # Quantize once per column, so complementary edges meet on pixel centers.
    inset = np.rint(np.abs(np.arange(96) + 0.5 - 48) / 3).astype(int)
    # A pair of exact half pixels must round in opposite directions.
    inset[48:] = 16 - inset[:48]
    edge = np.repeat(inset, 8)
    y = (np.arange(88 * 8)[:, None] + 0.5) / 8
    # Keep texture smooth inside the face while snapping only the outer rim.
    blend = np.clip(np.minimum(y - edge, 64 - edge - y) / 4, 0, 1)
    edge = edge + blend * (np.abs(x - 48) / 3 - edge)
    v = np.where(y < 64 - edge,
                 top + (y - edge) * (lip - top) / (64 - 2 * edge),
                 lip + (y - 64 + edge) * (bottom - lip) / 24)
    v = np.clip(v, top, bottom).astype(int)
    result = Image.fromarray(pixels[v, u, :3]).resize((96, 88), Image.Resampling.BOX)
    row = np.arange(88)[:, None]
    result.putalpha(Image.fromarray(((row >= inset) & (row < 88 - inset)).astype("uint8") * 255))
    return result


def fit(subject: Image.Image, size: tuple[int, int], margin: int, foot: int) -> Image.Image:
    canvas = Image.new("RGBA", size)
    w, h = size
    subject.thumbnail((w - 2 * margin, h - 2 * margin), Image.Resampling.LANCZOS)
    canvas.paste(subject, ((w - subject.width) // 2, h - foot - subject.height))
    return canvas


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=["tile", "portrait", "sprite"])
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--tolerance", type=int, default=16)
    parser.add_argument("--keep", nargs=2, type=int, action="append", default=[],
                        metavar=("X", "Y"), help="restore a keyed island at source coordinates")
    parser.add_argument("--cliff", type=float, default=0.2)
    args = parser.parse_args()
    with Image.open(args.source) as original:
        subject = cutout(original, args.tolerance, tuple(map(tuple, args.keep)))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    if args.kind == "tile":
        result = tile(subject, args.cliff)
    elif args.kind == "portrait":
        result = fit(subject, (512, 640), 0, 0)
    else:
        result = fit(subject, (128, 128), 10, 8)
        small = result.resize((64, 64), Image.Resampling.LANCZOS)
        small.save(args.output.with_stem(args.output.stem + "_64"))
    result.save(args.output)


if __name__ == "__main__":
    main()
