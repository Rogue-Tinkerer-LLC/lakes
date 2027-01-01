"""Build the bundled floor grid of one lake from its published survey."""

import argparse
import hashlib
import itertools
import json
import math
import shutil
import subprocess
import tomllib
import urllib.request
import zipfile
import zlib
from pathlib import Path

import numpy as np
import pyproj

import lakegrid
import soundings

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
RAW = REPO / "data/raw"
PROJ_GRIDS = RAW / "work/proj"
ASSETS = REPO / "assets/lakes"
LAKES = HERE / "lakes"

PROJ_GRID_URL = "https://cdn.proj.org/"

# How far past the grid the coordinate formula is fitted: 200 m.
FIT_MARGIN_FT = 656

STEP_FT = 0.1


def lake_ids():
    return sorted(path.parent.name for path in LAKES.glob("*/settings.toml"))


def load_settings(lake_id):
    text = (LAKES / lake_id / "settings.toml").read_text(encoding="utf-8")
    return {"id": lake_id, **tomllib.loads(text)}


def check_sha256(path, sha256):
    with path.open("rb") as file:
        actual = hashlib.file_digest(file, "sha256").hexdigest()
    if actual != sha256:
        raise SystemExit(f"{path} has SHA-256 {actual}, expected {sha256}")


def download(url, path, sha256):
    if path.exists():
        check_sha256(path, sha256)
        return
    print(f"Downloading {url}")
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_name(path.name + ".part")
    with urllib.request.urlopen(url) as response, partial.open("wb") as file:
        shutil.copyfileobj(response, file)
    check_sha256(partial, sha256)
    partial.rename(path)


def surface_path(lake):
    return RAW / lake["surface"]


def crc32(path):
    crc = 0
    with path.open("rb") as file:
        while block := file.read(1 << 20):
            crc = zlib.crc32(block, crc)
    return crc


def is_unpacked(archive, folder):
    """Whether the folder has every file of the archive, unchanged."""
    return all(
        (folder / member.filename).is_file()
        and crc32(folder / member.filename) == member.CRC
        for member in archive.infolist()
        if not member.is_dir()
    )


def unpack(archive_path, folder):
    """Unpack an archive, unless the folder already has all of it.

    GDAL reads a survey that was cut short with no error, and the floor comes out too
    deep. So the files are compared with the archive each time, and a new survey is
    moved into place only once all of it is unpacked.
    """
    with zipfile.ZipFile(archive_path) as archive:
        if is_unpacked(archive, folder):
            return
        print(f"Unpacking {archive_path}")
        partial = archive_path.with_name(archive_path.name + ".unpacking")
        if partial.exists():
            shutil.rmtree(partial)
        archive.extractall(partial)
    for path in list(partial.rglob("*")):
        if path.is_file():
            target = folder / path.relative_to(partial)
            target.parent.mkdir(parents=True, exist_ok=True)
            path.replace(target)
    shutil.rmtree(partial)


def fetch(lake):
    survey = lake["download"]
    archive_path = RAW / survey["file"]
    if surface_path(lake).exists() and not archive_path.exists():
        raise SystemExit(
            f"{surface_path(lake)} cannot be checked without {archive_path}. "
            "Remove it to download the survey again"
        )
    download(survey["url"], archive_path, survey["sha256"])
    unpack(archive_path, RAW / survey["unpack_to"])
    for name, sha256 in lake.get("proj_grids", {}).items():
        download(PROJ_GRID_URL + name, PROJ_GRIDS / name, sha256)


def pipeline(lake, name):
    # An explicit pipeline, because PROJ left to choose silently picks an operation
    # rated at 7 m when the accurate grids are missing. This fails instead.
    path = LAKES / lake["id"] / f"{name}.pipeline"
    return pyproj.Transformer.from_pipeline(path.read_text().strip())


def read_survey(lake):
    """The survey surface in feet, NaN for no data, and its west and north edges.

    The cells are the survey's own, before any are merged.
    """
    surface = surface_path(lake)
    info = json.loads(subprocess.check_output(["gdalinfo", "-json", str(surface)]))
    units_per_ft = lake.get("survey_m_per_ft", 1)
    west_ft, width_ft, row_turn, north_ft, col_turn, height_ft = (
        number / units_per_ft for number in info["geoTransform"]
    )
    if row_turn or col_turn:
        raise SystemExit(
            f"{surface} has rows or columns that do not run north and east"
        )
    # A size in meters is a hair off a whole number of feet.
    width_ft, height_ft = round(width_ft, 6), round(height_ft, 6)
    if not width_ft == -height_ft == lake.get("survey_cell_ft", lake["cell_ft"]):
        raise SystemExit(f"{surface} has cells of {width_ft} by {-height_ft} ft")
    cols, rows = info["size"]
    output = RAW / "work/survey.bin"
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["gdal_translate", "-q", "-of", "ENVI", str(surface), str(output)], check=True
    )
    band = info["bands"][0]
    # Kept as precise as the survey, because rounding here could make a floor deeper.
    dtype = np.dtype({"Float32": "<f4", "Float64": "<f8"}[band["type"]])
    floor_ft = np.fromfile(output, dtype=dtype).reshape(rows, cols)
    floor_ft[floor_ft == dtype.type(band["noDataValue"])] = np.nan
    return floor_ft, west_ft, north_ft


def merged_cells(lake):
    """How many of the survey's cells go into one of the lake's, in each direction."""
    count, rest = divmod(lake["cell_ft"], lake.get("survey_cell_ft", lake["cell_ft"]))
    if rest:
        raise SystemExit("cell_ft must be a multiple of survey_cell_ft")
    return int(count)


def merge_cells(floor_ft, count):
    """Merge each count by count block of cells into one, from the northwest corner.

    Each takes the highest floor in its block, rounded up to the step of the format, so
    that none is deeper than any part of the survey it covers.
    """
    if count == 1:
        return floor_ft
    rows, cols = floor_ft.shape
    whole = np.pad(
        floor_ft, ((0, -rows % count), (0, -cols % count)), constant_values=np.nan
    )
    blocks = whole.reshape(-1, count, whole.shape[1] // count, count)
    # Leaves out cells with no data, unless the whole block has none.
    highest = np.fmax.reduce(np.fmax.reduce(blocks, axis=3), axis=1).astype("f8")
    steps_per_ft = round(1 / STEP_FT)
    return np.ceil(highest * steps_per_ft) / steps_per_ft


def grid_soundings(lake, points, rings):
    """The lake's own cells from soundings and the shore, like those of read_floor."""
    settings = lake["points"]
    floor_ft, west_ft, north_ft = soundings.make_floor(
        points, rings, lake["cell_ft"], settings["longest_edge_ft"]
    )
    floor_ft = soundings.round_up(floor_ft + settings.get("to_datum_ft", 0), STEP_FT)
    return floor_ft, west_ft, north_ft


def read_floor(lake):
    """The floor of the lake's own cells in feet, NaN for no data, and the grid's west
    and north edges.
    """
    if "points" in lake:
        survey = soundings.read_survey(surface_path(lake), lake["points"])
        return grid_soundings(lake, *survey)
    floor_ft, west_ft, north_ft = read_survey(lake)
    return merge_cells(floor_ft, merged_cells(lake)), west_ft, north_ft


def points_over(lake, grid, count):
    """A count by count lattice over the grid and its margin.

    Returns WGS84 longitude and latitude, then survey easting and northing.
    """
    west_ft, north_ft = grid["west_ft"], grid["north_ft"]
    east_ft = west_ft + grid["cols"] * grid["cell_ft"]
    south_ft = north_ft - grid["rows"] * grid["cell_ft"]
    x, y = np.meshgrid(
        np.linspace(west_ft - FIT_MARGIN_FT, east_ft + FIT_MARGIN_FT, count),
        np.linspace(south_ft - FIT_MARGIN_FT, north_ft + FIT_MARGIN_FT, count),
    )
    lon, lat = pipeline(lake, "grid_to_wgs84").transform(
        x.ravel(), y.ravel(), errcheck=True
    )
    # Back again, because Pueblo's two pipelines differ by up to 0.3 ft in a few places
    # and the phone goes in this direction.
    easting, northing = pipeline(lake, "wgs84_to_grid").transform(
        lon, lat, errcheck=True
    )
    return lon, lat, easting, northing


def fit_from_wgs84(lake, grid):
    """Fit the formula the phone uses to get from WGS84 to the survey's grid."""
    lon, lat, easting, northing = points_over(lake, grid, 60)
    lon0 = round((lon.min() + lon.max()) / 2, 3)
    lat0 = round((lat.min() + lat.max()) / 2, 3)
    terms = lakegrid.polynomial_terms(lon - lon0, lat - lat0)

    def fit(target):
        return np.linalg.lstsq(terms, target)[0].round(6).tolist()

    return {
        "lon0": float(lon0),
        "lat0": float(lat0),
        "easting_ft": fit(easting),
        "northing_ft": fit(northing),
    }


def make_grid(lake, floor_ft, west_ft, north_ft):
    """Cut and trim a grid with its northwest corner at these feet.

    Returns the grid section of lake.json and the floor in feet.
    """
    cell_ft = lake["cell_ft"]
    floor_ft = np.where(floor_ft > lake["highest_floor_ft"], np.nan, floor_ft)
    valid = ~np.isnan(floor_ft)
    rows = np.flatnonzero(valid.any(axis=1))
    cols = np.flatnonzero(valid.any(axis=0))
    floor_ft = floor_ft[rows[0] : rows[-1] + 1, cols[0] : cols[-1] + 1]
    grid = {
        "file": "floor.gz",
        "rows": floor_ft.shape[0],
        "cols": floor_ft.shape[1],
        "west_ft": round(west_ft + int(cols[0]) * cell_ft, 6),
        "north_ft": round(north_ft - int(rows[0]) * cell_ft, 6),
        "cell_ft": cell_ft,
        **(
            {"survey_cell_ft": lake["survey_cell_ft"]} if merged_cells(lake) > 1 else {}
        ),
        **(
            {"longest_edge_ft": lake["points"]["longest_edge_ft"]}
            if "points" in lake
            else {}
        ),
        "base_ft": lake["base_ft"],
        "step_ft": STEP_FT,
        "highest_floor_ft": lake["highest_floor_ft"],
    }
    return grid, floor_ft


def make_asset(lake, floor_ft, west_ft, north_ft):
    """Cut, trim, and encode a grid with its northwest corner at these feet.

    Returns the lake.json contents and the full grid of integers.
    """
    grid, floor_ft = make_grid(lake, floor_ft, west_ft, north_ft)
    header = {
        "format": 3,
        "id": lake["id"],
        "name": lake["name"],
        "source": lake["source"],
        "horizontal_datum": "WGS84",
        "vertical_datum": lake["vertical_datum"],
        "grid": grid,
        "level_ft": {
            "min": lake.get(
                "min_level_ft", math.floor(float(np.nanmin(floor_ft)) * 10) / 10
            ),
            "max": lake["max_level_ft"],
        },
        "level_max_age_hours": lake["level_max_age_hours"],
        **({"fast_fall_ft": lake["fast_fall_ft"]} if "fast_fall_ft" in lake else {}),
        "gauge": lake["gauge"],
    }
    for key in (
        "ellipsoid_to_datum_ft",
        "msl_to_datum_ft",
        "magnetic_declination_deg",
        "magnetic_declination_date",
    ):
        if key in lake:
            header[key] = lake[key]
    return header, lakegrid.encode_floor(floor_ft, lake["base_ft"], STEP_FT)


def make_vectors(lake, grid, values):
    """Sample points for checking other readers of the format against this one."""
    cell_ft, highest_floor_ft = grid["cell_ft"], lake["highest_floor_ft"]
    rng = np.random.default_rng(2023)
    valid = values != lakegrid.NODATA
    floor_ft = np.where(valid, grid["base_ft"] + values * STEP_FT, np.nan)
    edges = np.diff(valid.astype("i1"), axis=1, prepend=0, append=0)
    starts, ends = edges[:, :-1] == 1, edges[:, 1:] == -1
    # NaN beside a no data cell, so the comparison below is then false.
    drop = np.abs(np.diff(floor_ft, axis=1, append=np.nan))
    to_wgs84 = pipeline(lake, "grid_to_wgs84")
    points = []

    def add(row, col):
        """The center of a cell, or a point off center for a fractional one."""
        easting = grid["west_ft"] + (col + 0.5) * cell_ft
        northing = grid["north_ft"] - (row + 0.5) * cell_ft
        lon, lat = to_wgs84.transform(easting, northing, errcheck=True)
        points.append((lat, lon))

    def add_cells(mask, count, beside=0):
        """Points in cells of the mask, or that many columns east of them."""
        cells = np.argwhere(mask)
        # Soundings can stop short of the cut, and then no cell is at it.
        for row, col in rng.choice(cells, min(count, len(cells)), replace=False):
            # Off center, but further from the edge than the formula can miss.
            down, right = rng.choice([-0.45, -0.3, 0, 0.3, 0.45], 2)
            add(row + down, col + beside + right)

    add_cells(floor_ft < lake["deep_ft"], 8)  # deep
    add_cells(drop > 5, 10)  # steep
    add_cells(starts, 6)
    add_cells(starts, 6, beside=-1)
    add_cells(ends, 6)
    add_cells(ends, 6, beside=1)
    add_cells(floor_ft > highest_floor_ft - STEP_FT / 2, 4)  # at the cutoff
    add_cells(ends & (floor_ft > highest_floor_ft - 1), 4, beside=1)  # past it

    run_row, run_start = np.nonzero(starts)
    run_end = np.nonzero(ends)[1]
    followed = np.flatnonzero(run_row[:-1] == run_row[1:])
    for run in rng.choice(followed, 6, replace=False):  # gaps between two runs
        add(run_row[run], (run_end[run] + run_start[run + 1]) / 2)

    empty = np.flatnonzero(~valid.any(axis=1))  # rows with no data at all
    for row in rng.choice(empty, min(3, len(empty)), replace=False):
        add(row, rng.integers(valid.shape[1]))

    last_row, last_col = valid.shape[0] - 1, valid.shape[1] - 1
    for offset in (0, 0.45, 0.55):  # center, just inside the edge, just outside
        add(-offset, rng.choice(np.flatnonzero(valid[0])))
        add(last_row + offset, rng.choice(np.flatnonzero(valid[-1])))
        add(rng.choice(np.flatnonzero(valid[:, 0])), -offset)
        add(rng.choice(np.flatnonzero(valid[:, -1])), last_col + offset)

    cells = np.argwhere(valid)
    for row, col in itertools.product((0, last_row), (0, last_col)):
        add(row, col)
        add(*cells[np.hypot(*(cells - (row, col)).T).argmin()])

    points += [(38.0, -104.8), (38.27, -104.0), (39.7392, -104.9903), (0.0, 0.0)]

    vectors = []
    for lat, lon in points:
        lat, lon = round(float(lat), 8), round(float(lon), 8)
        easting, northing = lakegrid.to_grid_ft(grid, lat, lon)
        found = lakegrid.read_floor(grid, values, lat, lon).item()
        found = None if math.isnan(found) else round(found, 2)
        vectors.append(
            {
                "lat": lat,
                "lon": lon,
                "easting_ft": round(easting.item(), 4),
                "northing_ft": round(northing.item(), 4),
                "floor_ft": found,
            }
        )
    return vectors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lake", choices=lake_ids())
    lake = load_settings(parser.parse_args().lake)
    if "gauge" not in lake:
        raise SystemExit(f"{lake['id']} has settings for its grid only, not its level")
    fetch(lake)
    pyproj.datadir.append_data_dir(str(PROJ_GRIDS))
    floor_ft, west_ft, north_ft = read_floor(lake)
    header, values = make_asset(lake, floor_ft, west_ft, north_ft)
    header["grid"]["from_wgs84"] = fit_from_wgs84(lake, header["grid"])
    assets = ASSETS / lake["id"]
    assets.mkdir(parents=True, exist_ok=True)
    (assets / header["grid"]["file"]).write_bytes(lakegrid.pack(values))
    (assets / "lake.json").write_text(
        json.dumps(header, indent=2) + "\n", encoding="utf-8"
    )
    vectors = make_vectors(lake, header["grid"], values)
    lines = ",\n".join("  " + json.dumps(vector) for vector in vectors)
    vectors_path = LAKES / lake["id"] / "vectors.json"
    vectors_path.write_text(f"[\n{lines}\n]\n", encoding="utf-8")
    print(f"Wrote {assets} and {vectors_path}")


if __name__ == "__main__":
    main()
