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
    """Store only the valid cells, as runs. The layout is described in README.md.

    Gzipped with no timestamp or file name, so reruns are identical.
    """
    valid = values != NODATA
    # 1 where a run starts, -1 just past where it ends.
    edges = np.diff(valid.astype("i1"), axis=1, prepend=0, append=0)
    run_row, run_col = np.nonzero(edges == 1)
    run_end = np.nonzero(edges == -1)[1]
    runs_per_row = np.bincount(run_row, minlength=len(values))
    row_runs = np.concatenate([[0], np.cumsum(runs_per_row)])
    run_values = np.concatenate([[0], np.cumsum(run_end - run_col)])

    buffer = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buffer, mtime=0) as file:
        for table in (row_runs, run_col, run_values):
            file.write(table.astype("<u4").tobytes())
        file.write(values[valid].astype("<u2").tobytes())
    return buffer.getvalue()


def unpack(packed, rows, cols):
    """The inverse of pack: a full grid with NODATA between the runs."""
    raw = gzip.decompress(packed)
    row_runs = np.frombuffer(raw, "<u4", rows + 1)
    runs = int(row_runs[-1])
    run_col = np.frombuffer(raw, "<u4", runs, row_runs.nbytes)
    run_values = np.frombuffer(raw, "<u4", runs + 1, row_runs.nbytes + run_col.nbytes)
    stored = np.frombuffer(
        raw, "<u2", offset=row_runs.nbytes + run_col.nbytes + run_values.nbytes
    )
    if len(stored) != run_values[-1]:
        raise ValueError(f"grid holds {len(stored)} values, expected {run_values[-1]}")
    values = np.full((rows, cols), NODATA, dtype="<u2")
    for row in range(rows):
        for run in range(row_runs[row], row_runs[row + 1]):
            found = stored[run_values[run] : run_values[run + 1]]
            values[row, run_col[run] : run_col[run] + len(found)] = found
    return values


def load(folder):
    """Read lake.json and its grid. Returns the header and the full grid."""
    header = json.loads((folder / "lake.json").read_text(encoding="utf-8"))
    grid = header["grid"]
    packed = (folder / grid["file"]).read_bytes()
    return header, unpack(packed, grid["rows"], grid["cols"])


def to_grid_ft(grid, lat, lon):
    """Easting and northing in the survey's own coordinates, from WGS84 degrees."""
    fit = grid["from_wgs84"]
    x = np.atleast_1d(np.asarray(lon, dtype="f8")) - fit["lon0"]
    y = np.atleast_1d(np.asarray(lat, dtype="f8")) - fit["lat0"]
    terms = polynomial_terms(x, y)
    return terms @ np.array(fit["easting_ft"]), terms @ np.array(fit["northing_ft"])


def polynomial_terms(x, y):
    return np.stack([np.ones_like(x), x, y, x * x, x * y, y * y], axis=1)


def read_floor(grid, values, lat, lon):
    """Floor elevation in feet at each point, or NaN where there is no reading.

    `grid` is the "grid" section of lake.json. Reads the cell the point is in.
    """
    easting, northing = to_grid_ft(grid, lat, lon)
    row = np.floor((grid["north_ft"] - northing) / grid["cell_ft"]).astype(int)
    col = np.floor((easting - grid["west_ft"]) / grid["cell_ft"]).astype(int)
    inside = (row >= 0) & (row < values.shape[0]) & (col >= 0) & (col < values.shape[1])
    stored = values[np.where(inside, row, 0), np.where(inside, col, 0)]
    found = inside & (stored != NODATA)
    return np.where(found, grid["base_ft"] + stored * grid["step_ft"], np.nan)
