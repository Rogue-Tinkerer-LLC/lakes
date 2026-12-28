"""Build the bundled Pueblo Reservoir floor grid from the published survey."""

import hashlib
import json
import math
import os
import shutil
import subprocess
import urllib.request
import zipfile
from pathlib import Path

import numpy as np

import lakegrid

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
RAW = REPO / "data/raw"
PROJ_GRIDS = RAW / "work/proj"
ASSETS = REPO / "assets/lakes/pueblo"

SURVEY = RAW / "Pueblo Reservoir 2023 - Topobathymetric Data"
SURFACE = (
    SURVEY
    / "Topobathymetric Surface"
    / "Topobathymetric_CO_2023_PuebloReservoir_SurfaceDEM_NGVD29.tif"
)

SURVEY_ZIP = RAW / "pueblo_2023_topobathy.zip"
SURVEY_ZIP_URL = (
    "https://data.usbr.gov/rise/content-rise-public/rise/catalog-item/binary/"
    "Pueblo%20Reservoir%202023%20-%20Topobathymetric%20Data_0.zip"
)
SURVEY_ZIP_SHA256 = "72343da95f8a63f99de1d1b3acf5a4c75726e798f76eae144fdcefad8ea3c9a2"

PROJ_GRID_URL = "https://cdn.proj.org/"
PROJ_GRID_SHA256 = {
    "us_noaa_g2018u0.tif": (
        "fa9a407ac7ee3f5a3694008e4bcd09ce9cc250452f0c3b11700a4960340abce2"
    ),
    "us_noaa_nadcon5_nad27_nad83_1986_conus.tif": (
        "c7d587e0d0b39b9f46c7de850b9a6a468c17b7139f82a313aa43aa4a64d94fa8"
    ),
    "us_noaa_nadcon5_nad83_1986_nad83_harn_conus.tif": (
        "e12ac2e886edafe616e0994c610ad3daa01db17c00d0e9938145d956f249fc2f"
    ),
    "us_noaa_nadcon5_nad83_2007_nad83_2011_conus.tif": (
        "560d65e871afdcfed3d736074f5b3b82cb2fd74d25f988cc556824eceeafce96"
    ),
    "us_noaa_nadcon5_nad83_fbn_nad83_2007_conus.tif": (
        "73ea6609fcdbc971771dc0481be19f4d6aa5118ddbd3e0734ff1cf0facf0f40a"
    ),
    "us_noaa_nadcon5_nad83_harn_nad83_fbn_conus.tif": (
        "703434db8e87dd5c35579151410a9e5892d5769f4f2f9c6b0e2b700ae537e2ff"
    ),
}

WEST, SOUTH, EAST, NORTH = -104.934, 38.2266, -104.72425, 38.3414
# 1.5 m, just under the survey's 5 ft, so that no survey cell is skipped.
DLON, DLAT = 0.0000171, 0.0000135
GDAL_NODATA = -9999

HIGHEST_FLOOR_FT = 4900.0
BASE_FT = 4700.0
STEP_FT = 0.1


def download(url, path, sha256):
    if path.exists():
        return
    print(f"Downloading {url}")
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_name(path.name + ".part")
    with urllib.request.urlopen(url) as response, partial.open("wb") as file:
        shutil.copyfileobj(response, file)
    with partial.open("rb") as file:
        actual = hashlib.file_digest(file, "sha256").hexdigest()
    if actual != sha256:
        raise SystemExit(f"{partial} has SHA-256 {actual}, expected {sha256}")
    partial.rename(path)


def fetch():
    download(SURVEY_ZIP_URL, SURVEY_ZIP, SURVEY_ZIP_SHA256)
    for name, sha256 in PROJ_GRID_SHA256.items():
        download(PROJ_GRID_URL + name, PROJ_GRIDS / name, sha256)
    if not SURFACE.exists():
        print(f"Unpacking {SURVEY_ZIP}")
        with zipfile.ZipFile(SURVEY_ZIP) as archive:
            archive.extractall(RAW)


def warp():
    """Resample the survey surface to a WGS84 grid. Returns feet, NaN for no data."""
    output = RAW / "work/floor_wgs84.bin"
    subprocess.run(
        [
            "gdalwarp",
            "-overwrite",
            # The survey ships a pyramid of coarser copies. GDAL would read from it
            # without saying so, which triples the error on steep floor.
            *("-ovr", "NONE"),
            *("-s_srs", "EPSG:26755"),
            *("-t_srs", "OGC:CRS84"),
            # Left to choose, PROJ silently picks an operation rated at 7 m when the
            # accurate grids are missing. An explicit pipeline fails instead.
            *("-ct", (HERE / "grid_to_wgs84.pipeline").read_text().strip()),
            *("-et", "0.01"),
            *("-te", str(WEST), str(SOUTH), str(EAST), str(NORTH)),
            *("-tr", str(DLON), str(DLAT)),
            *("-r", "near"),
            *("-ot", "Float32"),
            *("-dstnodata", str(GDAL_NODATA)),
            *("-of", "ENVI"),
            str(SURFACE),
            str(output),
        ],
        # Searched before the system PROJ folder, which still supplies proj.db.
        env={**os.environ, "PROJ_USER_WRITABLE_DIRECTORY": str(PROJ_GRIDS)},
        check=True,
    )
    shape = round((NORTH - SOUTH) / DLAT), round((EAST - WEST) / DLON)
    floor_ft = np.fromfile(output, dtype="<f4").reshape(shape)
    floor_ft[floor_ft == GDAL_NODATA] = np.nan
    return floor_ft


def make_asset(floor_ft, north, west):
    """Cut, trim, and encode a grid whose first cell center is at (north, west).

    Returns the lake.json contents and the full grid of integers.
    """
    floor_ft = np.where(floor_ft > HIGHEST_FLOOR_FT, np.nan, floor_ft)
    valid = ~np.isnan(floor_ft)
    rows = np.flatnonzero(valid.any(axis=1))
    cols = np.flatnonzero(valid.any(axis=0))
    floor_ft = floor_ft[rows[0] : rows[-1] + 1, cols[0] : cols[-1] + 1]
    header = {
        "format": 2,
        "id": "pueblo",
        "name": "Pueblo Reservoir",
        "source": {
            "publisher": "Bureau of Reclamation",
            "title": (
                "Pueblo Reservoir (Colorado) Sedimentation Survey Geospatial Data 2023"
            ),
            "url": "https://data.usbr.gov/catalog/4596/item/133939",
            "survey_year": 2023,
            "license": "CC0-1.0",
        },
        "horizontal_datum": "WGS84",
        "vertical_datum": "NGVD29",
        "grid": {
            "file": "floor.gz",
            "rows": floor_ft.shape[0],
            "cols": floor_ft.shape[1],
            "north": round(north - int(rows[0]) * DLAT, 9),
            "west": round(west + int(cols[0]) * DLON, 9),
            "dlat": DLAT,
            "dlon": DLON,
            "base_ft": BASE_FT,
            "step_ft": STEP_FT,
        },
        "level_ft": {
            "min": math.floor(float(np.nanmin(floor_ft)) * 10) / 10,
            "max": 4898.7,
        },
        "ellipsoid_to_datum_ft": {
            "c": 60.980,
            "lon0": -104.78,
            "lat0": 38.27,
            "per_deg_lon": 14.551,
            "per_deg_lat": -0.440,
        },
        "msl_to_datum_ft": -0.6,
    }
    return header, lakegrid.encode_floor(floor_ft, BASE_FT, STEP_FT)


def make_vectors(grid, values):
    """Sample points for checking other readers of the format against this one."""
    rng = np.random.default_rng(2023)
    valid = values != lakegrid.NODATA
    floor_ft = np.where(valid, BASE_FT + values * STEP_FT, np.nan)
    edges = np.diff(valid.astype("i1"), axis=1, prepend=0, append=0)
    starts, ends = edges[:, :-1] == 1, edges[:, 1:] == -1
    # NaN beside a no data cell, so the comparison below is then false.
    drop = np.abs(np.diff(floor_ft, axis=1, append=np.nan))
    points = []

    def add(row, col):
        points.append((grid["north"] - row * DLAT, grid["west"] + col * DLON))

    def add_cells(mask, count, beside=0):
        """Points in cells of the mask, or that many columns east of them."""
        for row, col in rng.choice(np.argwhere(mask), count, replace=False):
            # Off center, but clear of ties for the nearest cell.
            down, right = rng.choice([-0.45, -0.3, 0, 0.3, 0.45], 2)
            add(row + down, col + beside + right)

    add_cells(floor_ft < 4790, 8)  # deep
    add_cells(drop > 5, 10)  # steep
    add_cells(starts, 6)
    add_cells(starts, 6, beside=-1)
    add_cells(ends, 6)
    add_cells(ends, 6, beside=1)
    add_cells(floor_ft > HIGHEST_FLOOR_FT - STEP_FT / 2, 4)  # at the cutoff
    add_cells(ends & (floor_ft > HIGHEST_FLOOR_FT - 1), 4, beside=1)  # past it

    run_row, run_start = np.nonzero(starts)
    run_end = np.nonzero(ends)[1]
    followed = np.flatnonzero(run_row[:-1] == run_row[1:])
    for run in rng.choice(followed, 6, replace=False):  # gaps between two runs
        add(run_row[run], (run_end[run] + run_start[run + 1]) / 2)

    for row in rng.choice(np.flatnonzero(~valid.any(axis=1)), 3, replace=False):
        add(row, rng.integers(valid.shape[1]))  # rows with no data at all

    last_row, last_col = valid.shape[0] - 1, valid.shape[1] - 1
    for offset in (-0.25, 0.4, 0.6):  # inside, within half a cell, and beyond it
        add(-offset, rng.choice(np.flatnonzero(valid[0])))
        add(last_row + offset, rng.choice(np.flatnonzero(valid[-1])))
        add(rng.choice(np.flatnonzero(valid[:, 0])), -offset)
        add(rng.choice(np.flatnonzero(valid[:, -1])), last_col + offset)

    points += [(38.0, -104.8), (38.27, -104.0), (39.7392, -104.9903), (0.0, 0.0)]

    vectors = []
    for lat, lon in points:
        lat, lon = round(float(lat), 8), round(float(lon), 8)
        found = lakegrid.read_floor(grid, values, lat, lon).item()
        found = None if math.isnan(found) else round(found, 2)
        vectors.append({"lat": lat, "lon": lon, "floor_ft": found})
    return vectors


def main():
    fetch()
    header, values = make_asset(warp(), NORTH - DLAT / 2, WEST + DLON / 2)
    ASSETS.mkdir(parents=True, exist_ok=True)
    (ASSETS / header["grid"]["file"]).write_bytes(lakegrid.pack(values))
    (ASSETS / "lake.json").write_text(
        json.dumps(header, indent=2) + "\n", encoding="utf-8"
    )
    vectors = make_vectors(header["grid"], values)
    lines = ",\n".join("  " + json.dumps(vector) for vector in vectors)
    (HERE / "vectors.json").write_text(f"[\n{lines}\n]\n", encoding="utf-8")
    print(f"Wrote {ASSETS} and {HERE / 'vectors.json'}")


if __name__ == "__main__":
    main()
