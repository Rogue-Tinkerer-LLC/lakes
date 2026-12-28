"""Draw the app icon from the published survey of Pueblo Reservoir.

Usage: python tools/icon/build.py path/to/SurfaceDEM.tif

Needs `gdalwarp`, and writes every icon under android/ and ios/.
"""

import argparse
import json
import math
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

REPO = Path(__file__).resolve().parents[2]
ANDROID_RES = Path("android/app/src/main/res")
ICONSET = Path("ios/Runner/Assets.xcassets/AppIcon.appiconset")

FULL_POOL_FT = 4880.32
# About 5 m, in the survey's US feet. Far finer than the icon can show.
CELL_FT = 16.4
GDAL_NODATA = -9999
MARGIN_CELLS = 100

# The shape is drawn once on this canvas and scaled down to each size.
CANVAS = 4096
PADDING = 0.12
# An adaptive icon layer is 108 dp wide, and only a 66 dp circle is never masked.
LAYER_DP, SAFE_DP, MARGIN_DP = 108, 66, 1.5
OUTLINE = 5 / 1024

NAVY = "#0B2545"
PALE = "#DCE9FF"
# Shallow to deep, in even steps of brightness, so that hue is never needed.
BANDS = ["#DCE9FF", "#B4CEFF", "#8AB0FA", "#5B90F0", "#2F6FE0"]
BAND_EDGES_FT = [15, 35, 60, 90]

DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
LEGACY_DP = 48

ADAPTIVE_XML = """\
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
"""

COLOR_XML = f"""\
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">{NAVY}</color>
</resources>
"""


def rgb(hex_color):
    return tuple(int(hex_color[i : i + 2], 16) for i in (1, 3, 5))


def read_survey(path):
    """The survey surface in feet on cells of about 5 m, NaN for no data."""
    with tempfile.TemporaryDirectory() as folder:
        output = Path(folder) / "floor.bin"
        subprocess.run(
            [
                "gdalwarp",
                "-q",
                # Read the full data, not the pyramid of coarser copies.
                *("-ovr", "NONE"),
                *("-tr", str(CELL_FT), str(CELL_FT)),
                *("-r", "average"),
                *("-ot", "Float32"),
                *("-dstnodata", str(GDAL_NODATA)),
                *("-of", "ENVI"),
                str(path),
                str(output),
            ],
            check=True,
        )
        header = dict(
            line.split("=", 1)
            for line in output.with_suffix(".hdr").read_text().splitlines()
            if "=" in line
        )
        header = {key.strip(): value.strip() for key, value in header.items()}
        shape = int(header["lines"]), int(header["samples"])
        floor_ft = np.fromfile(output, dtype="<f4").reshape(shape)
    floor_ft[floor_ft == GDAL_NODATA] = np.nan
    return floor_ft


def largest_body(water):
    """The largest 8-connected region of a mask, found run by run."""
    parents, runs, previous = [], [], []

    def find(i):
        while parents[i] != i:
            parents[i] = parents[parents[i]]
            i = parents[i]
        return i

    for row, line in enumerate(water):
        edges = np.flatnonzero(np.diff(line.astype(np.int8), prepend=0, append=0))
        current, above = [], 0
        for start, end in zip(edges[::2].tolist(), edges[1::2].tolist(), strict=True):
            index = len(parents)
            parents.append(index)
            runs.append((row, start, end))
            current.append((start, end, index))
            while above < len(previous) and previous[above][1] < start:
                above += 1
            other = above
            while other < len(previous) and previous[other][0] <= end:
                parents[find(previous[other][2])] = find(index)
                other += 1
        previous = current

    sizes = {}
    for i, (_, start, end) in enumerate(runs):
        sizes[find(i)] = sizes.get(find(i), 0) + end - start
    largest = max(sizes, key=sizes.get)
    body = np.zeros_like(water)
    for i, (row, start, end) in enumerate(runs):
        if find(i) == largest:
            body[row, start:end] = True
    return body


def blur(field, sigma):
    radius = math.ceil(3 * sigma)
    offsets = np.arange(-radius, radius + 1)
    weights = np.exp(-0.5 * (offsets / sigma) ** 2)
    weights = (weights / weights.sum()).astype("f4")
    for axis in (0, 1):
        pad = [(radius, radius) if a == axis else (0, 0) for a in (0, 1)]
        padded = np.pad(field, pad)
        total = np.zeros_like(field)
        for i, weight in enumerate(weights):
            window = [slice(None)] * 2
            window[axis] = slice(i, i + field.shape[axis])
            total += weight * padded[tuple(window)]
        field = total
    return field


class Lake:
    def __init__(self, floor_ft):
        water = np.nan_to_num(floor_ft, nan=np.inf) <= FULL_POOL_FT
        body = largest_body(water)
        depth = np.where(body, FULL_POOL_FT - floor_ft, 0)
        self.water = np.pad(body, MARGIN_CELLS).astype("f4")
        self.depth = np.pad(depth, MARGIN_CELLS).astype("f4")

        core = body[1:-1, 1:-1] & body[:-2, 1:-1] & body[2:, 1:-1]
        core &= body[1:-1, :-2] & body[1:-1, 2:]
        inner = np.zeros_like(body)
        inner[1:-1, 1:-1] = core
        rows, cols = np.nonzero(body & ~inner)
        self.shore = np.column_stack([cols, rows]) + float(MARGIN_CELLS)

        # Turn the long axis onto the diagonal, where the lake fits largest.
        rows, cols = np.nonzero(body)
        values, vectors = np.linalg.eigh(np.cov(np.vstack([cols, rows])))
        axis = vectors[:, values.argmax()]
        turn = math.pi / 4 - math.atan(axis[1] / axis[0])
        self.rotation = np.array(
            [[math.cos(turn), -math.sin(turn)], [math.sin(turn), math.cos(turn)]]
        )

    def square_view(self):
        """(scale, center) that fills a square icon up to its padding."""
        turned = self.shore @ self.rotation.T
        low, high = turned.min(axis=0), turned.max(axis=0)
        scale = CANVAS * (1 - 2 * PADDING) / (high - low).max()
        return scale, self.rotation.T @ ((low + high) / 2)

    def adaptive_view(self):
        """(scale, center) that keeps the whole lake inside the safe circle."""
        center = self.shore.mean(axis=0)
        # Badoiu and Clarkson's approximation of the smallest enclosing circle.
        for i in range(1, 2000):
            far = self.shore[((self.shore - center) ** 2).sum(axis=1).argmax()]
            center = center + (far - center) / (i + 1)
        radius = math.sqrt(((self.shore - center) ** 2).sum(axis=1).max())
        fit = (SAFE_DP / 2 - MARGIN_DP) / LAYER_DP - OUTLINE
        return CANVAS * fit / radius, center

    def _sample(self, field, scale, center):
        inverse = self.rotation.T / scale
        shift = center - inverse @ np.full(2, CANVAS / 2)
        coefficients = (*inverse[0], shift[0], *inverse[1], shift[1])
        # Pillow puts pixel centers at half integers, and the grid at whole ones.
        coefficients = np.array(coefficients) + (0, 0, 0.5, 0, 0, 0.5)
        sampled = Image.fromarray(field).transform(
            (CANVAS, CANVAS),
            Image.Transform.AFFINE,
            tuple(coefficients),
            Image.Resampling.BILINEAR,
        )
        return np.asarray(sampled)

    def draw(self, view):
        """The shaded lake and its silhouette, both on a transparent canvas."""
        scale, center = view
        pixel = CANVAS / 1024
        # A threshold under one half keeps the thin arms.
        smooth = blur(self.water, 0.9 * pixel / scale)
        water = self._sample(smooth, scale, center) > 0.42
        silhouette = outline(water)

        sigma = 5 * pixel / scale
        weight = blur(self.water, sigma)
        depth = blur(self.depth, sigma) / np.maximum(weight, 1e-6)
        bands = np.digitize(self._sample(depth, scale, center), BAND_EDGES_FT)

        colors = np.zeros((CANVAS, CANVAS, 4), dtype=np.uint8)
        colors[silhouette] = (*rgb(PALE), 255)
        palette = np.array([(*rgb(c), 255) for c in BANDS], dtype=np.uint8)
        colors[water] = palette[bands[water]]

        white = np.zeros_like(colors)
        white[silhouette] = 255
        return Image.fromarray(colors), Image.fromarray(white)


def outline(mask):
    """The mask grown by the outline width."""
    interior = mask.copy()
    for axis in (0, 1):
        for step in (1, -1):
            interior &= np.roll(mask, step, axis)
    grown = Image.fromarray(mask.astype(np.uint8) * 255)
    draw = ImageDraw.Draw(grown)
    r = round(OUTLINE * CANVAS)
    for row, col in zip(*np.nonzero(mask & ~interior), strict=True):
        draw.ellipse((int(col) - r, int(row) - r, int(col) + r, int(row) + r), fill=255)
    return np.asarray(grown) > 0


def on_navy(layer):
    canvas = Image.new("RGBA", layer.size, (*rgb(NAVY), 255))
    canvas.alpha_composite(layer)
    return canvas.convert("RGB")


def save(image, path, size, resampling):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.resize((size, size), resampling).save(path)


def ios_sizes(iconset):
    """Pixel size of every file that Contents.json names."""
    contents = json.loads((iconset / "Contents.json").read_text(encoding="utf-8"))
    return {
        entry["filename"]: round(
            float(entry["size"].split("x")[0]) * int(entry["scale"].removesuffix("x"))
        )
        for entry in contents["images"]
    }


def write_icons(floor_ft, root):
    """Write every icon into the Flutter project at `root`."""
    lake = Lake(floor_ft)
    square = on_navy(lake.draw(lake.square_view())[0])
    foreground, monochrome = lake.draw(lake.adaptive_view())

    res = root / ANDROID_RES
    for density, factor in DENSITIES.items():
        folder = res / f"mipmap-{density}"
        legacy = round(LEGACY_DP * factor)
        save(square, folder / "ic_launcher.png", legacy, Image.Resampling.LANCZOS)
        # Box filtering cannot ring, so nothing leaks outside the safe circle.
        layer = round(LAYER_DP * factor)
        for name, image in (("foreground", foreground), ("monochrome", monochrome)):
            path = folder / f"ic_launcher_{name}.png"
            save(image, path, layer, Image.Resampling.BOX)
    for path, text in (
        (res / "mipmap-anydpi-v26/ic_launcher.xml", ADAPTIVE_XML),
        (res / "values/ic_launcher_background.xml", COLOR_XML),
    ):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    iconset = root / ICONSET
    for name, size in ios_sizes(iconset).items():
        save(square, iconset / name, size, Image.Resampling.LANCZOS)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("surface", type=Path, help="the survey's surface GeoTIFF")
    write_icons(read_survey(parser.parse_args().surface), REPO)


if __name__ == "__main__":
    main()
