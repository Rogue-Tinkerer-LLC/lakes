"""The bundled lake floor format: encoding, decoding, and the reference lookup."""

import gzip
import io
import json

import numpy as np

NODATA = 65535


def encode_floor(floor_ft, base_ft, step_ft):
    """Turn floor elevations in feet (NaN for no data) into the stored integers."""
    values = np.full(floor_ft.shape, NODATA, dtype="<u2")
    valid = ~np.isnan(floor_ft)
    scaled = np.rint((floor_ft[valid].astype("f8") - base_ft) / step_ft)
    if scaled.size and (scaled.min() < 0 or scaled.max() >= NODATA):
        raise ValueError("floor elevation does not fit in 16 bits")
    values[valid] = scaled
    return values


def pack(values):
    """Gzip the integers with no timestamp or file name, so reruns are identical."""
    buffer = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buffer, mtime=0) as file:
        file.write(values.astype("<u2").tobytes())
    return buffer.getvalue()


def load(folder):
    """Read lake.json and its grid. Returns the header and the stored integers."""
    header = json.loads((folder / "lake.json").read_text(encoding="utf-8"))
    grid = header["grid"]
    raw = gzip.decompress((folder / grid["file"]).read_bytes())
    values = np.frombuffer(raw, dtype="<u2").reshape(grid["rows"], grid["cols"])
    return header, values


def read_floor(grid, values, lat, lon):
    """Floor elevation in feet at each point, or NaN where there is no reading.

    `grid` is the "grid" section of lake.json. Bilinear when all four surrounding
    cell centers are valid, otherwise the nearest cell center if that one is valid.
    """
    row = (grid["north"] - np.atleast_1d(np.asarray(lat, dtype="f8"))) / grid["dlat"]
    col = (np.atleast_1d(np.asarray(lon, dtype="f8")) - grid["west"]) / grid["dlon"]

    def floor_at(r, c):
        inside = (r >= 0) & (r < values.shape[0]) & (c >= 0) & (c < values.shape[1])
        stored = values[np.where(inside, r, 0), np.where(inside, c, 0)]
        found = inside & (stored != grid["nodata"])
        return np.where(found, grid["base_ft"] + stored * grid["step_ft"], np.nan)

    top, left = np.floor(row).astype(int), np.floor(col).astype(int)
    down, right = row - top, col - left
    # A no data corner is NaN, and NaN carries through the sum even at zero weight.
    bilinear = (
        floor_at(top, left) * (1 - down) * (1 - right)
        + floor_at(top, left + 1) * (1 - down) * right
        + floor_at(top + 1, left) * down * (1 - right)
        + floor_at(top + 1, left + 1) * down * right
    )
    nearest = floor_at(np.floor(row + 0.5).astype(int), np.floor(col + 0.5).astype(int))
    return np.where(np.isnan(bilinear), nearest, bilinear)
