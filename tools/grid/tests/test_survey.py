"""Checks of the bundled grid against the published survey. Needs data/raw/."""

import csv
import json
import subprocess

import numpy as np
import pyproj
import pytest

import build
import lakegrid

STORAGE_TABLE = build.RAW / "PuebloReservoir_PuebloDam_CO00299_2023_ACAP2_RISE.csv"

pytestmark = pytest.mark.skipif(
    not (build.SURFACE.exists() and STORAGE_TABLE.exists()),
    reason="survey files are not in data/raw/ (see tools/grid/README.md)",
)

# Stated in the survey report and in the storage table: NGVD29 = NAVD88 - 2.73 ft.
NAVD88_TO_NGVD29_FT = -2.73
US_SURVEY_FT_PER_M = 3937 / 1200
SQ_M_PER_ACRE = 4046.8564224

GRID_TO_WGS84 = (build.HERE / "grid_to_wgs84.pipeline").read_text().strip()
WGS84_TO_GRID = (build.HERE / "wgs84_to_grid.pipeline").read_text().strip()

NAD27_STATE_PLANE_TO_DEGREES = (
    GRID_TO_WGS84.split(" +step +proj=gridshift")[0]
    + " +step +proj=unitconvert +xy_in=rad +xy_out=deg"
)
# From EPSG:6432, then the same NAD83(2011) to WGS84 steps the survey surface gets.
SONAR_TO_WGS84 = (
    "+proj=pipeline +step +proj=unitconvert +xy_in=us-ft +xy_out=m "
    "+step +inv +proj=lcc +lat_0=36.6666666666667 +lon_0=-105.5 "
    "+lat_1=38.4333333333333 +lat_2=37.2333333333333 "
    "+x_0=914401.828803657 +y_0=304800.609601219 +ellps=GRS80 "
    "+step +proj=cart" + GRID_TO_WGS84.split("+step +proj=cart", 1)[1]
)
# WGS84 ellipsoidal height to NAD83(2011) ellipsoidal height, then GEOID18.
WGS84_TO_NAVD88_M = (
    WGS84_TO_GRID.split(" +step +inv +proj=gridshift")[0]
    + " +step +proj=vgridshift +grids=us_noaa_g2018u0.tif"
)


@pytest.fixture(scope="module", autouse=True)
def proj_grids():
    pyproj.datadir.append_data_dir(str(build.PROJ_GRIDS))


@pytest.fixture(scope="module")
def bundled():
    return lakegrid.load(build.ASSETS)


@pytest.fixture(scope="module")
def sonar():
    """A fixed sample of raw soundings: longitude, latitude, NAVD88 feet."""
    files = sorted((build.SURVEY / "Original Bathymetric Data").glob("*.csv"))
    points = np.concatenate([np.loadtxt(file, delimiter=",") for file in files])
    rng = np.random.default_rng(2023)
    x, y, z = points[rng.choice(len(points), 250_000, replace=False)].T
    lon, lat = pyproj.Transformer.from_pipeline(SONAR_TO_WGS84).transform(
        x, y, errcheck=True
    )
    return lon, lat, z


def offset_m(lon, lat, other_lon, other_lat):
    return pyproj.Geod(ellps="WGS84").inv(lon, lat, other_lon, other_lat)[2]


def lake_points(bundled, count):
    """Cell centers with a floor below 4880 ft, spread over the whole lake."""
    header, values = bundled
    grid = header["grid"]
    row, col = np.nonzero(values < (4880 - grid["base_ft"]) / grid["step_ft"])
    pick = np.random.default_rng(2023).choice(len(row), count, replace=False)
    lat = grid["north"] - row[pick] * grid["dlat"]
    lon = grid["west"] + col[pick] * grid["dlon"]
    return lon, lat


def misplaced(lon, lat):
    """The point with no datum shift, and under PROJ's choice when it has no grids.

    That choice is EPSG:1175. It is rated at 7 m but lands about 1 m off here.
    """
    x, y = pyproj.Transformer.from_pipeline(WGS84_TO_GRID).transform(lon, lat)
    nad27_lon, nad27_lat = pyproj.Transformer.from_pipeline(
        NAD27_STATE_PLANE_TO_DEGREES
    ).transform(x, y)
    helmert = pyproj.Transformer.from_pipeline(
        "urn:ogc:def:coordinateOperation:EPSG::1175"
    )
    fallback_lat, fallback_lon = helmert.transform(nad27_lat, nad27_lon)
    return (nad27_lon, nad27_lat), (fallback_lon, fallback_lat)


def test_accurate_datum_shift_is_not_the_fallback(bundled):
    lon, lat = lake_points(bundled, 1000)
    x, y = pyproj.Transformer.from_pipeline(WGS84_TO_GRID).transform(
        lon, lat, errcheck=True
    )
    back = pyproj.Transformer.from_pipeline(GRID_TO_WGS84).transform(
        x, y, errcheck=True
    )
    unshifted, fallback = misplaced(lon, lat)
    from_unshifted = offset_m(lon, lat, *unshifted)
    from_fallback = offset_m(lon, lat, *fallback)
    print(
        f"\nno shift is off by {from_unshifted.min():.1f} to {from_unshifted.max():.1f}"
        f" m, fallback by {from_fallback.min():.1f} to {from_fallback.max():.1f} m"
    )

    assert offset_m(lon, lat, *back).max() < 0.01
    assert from_unshifted == pytest.approx(48.3, abs=1)
    assert from_fallback == pytest.approx(1.0, abs=0.2)


def test_source_cells_are_read_back_unchanged(bundled):
    dx, _, _, dy, west, north = np.loadtxt(build.SURFACE.with_suffix(".tfw"))
    info = subprocess.check_output(["gdalinfo", "-json", str(build.SURFACE)])
    cols, rows = json.loads(info)["size"]
    rng = np.random.default_rng(2023)
    col, row = rng.integers(cols, size=300_000), rng.integers(rows, size=300_000)
    lines = subprocess.run(
        ["gdallocationinfo", "-valonly", str(build.SURFACE)],
        input="\n".join(f"{c} {r}" for c, r in zip(col, row, strict=True)),
        stdout=subprocess.PIPE,
        text=True,
        check=True,
    ).stdout.splitlines()
    # A blank line is a cell with no data.
    source_ft = np.array([float(line) if line else np.nan for line in lines])
    below = source_ft <= build.HIGHEST_FLOOR_FT
    lon, lat = pyproj.Transformer.from_pipeline(GRID_TO_WGS84).transform(
        west + col[below] * dx, north + row[below] * dy, errcheck=True
    )

    header, values = bundled
    found = lakegrid.read_floor(header["grid"], values, lat, lon)
    same = np.abs(found - source_ft[below]) <= header["grid"]["step_ft"]
    print(f"\n{same.mean():.3%} of {len(same)} survey cells read back within one step")

    assert len(same) > 20_000
    assert same.mean() >= 0.99


def test_sonar_agrees_with_the_bundled_floor(bundled, sonar):
    header, values = bundled
    lon, lat, navd88_ft = sonar
    found = lakegrid.read_floor(header["grid"], values, lat, lon)
    read = ~np.isnan(found)
    without_datum = navd88_ft[read] - found[read]
    residual = without_datum + NAVD88_TO_NGVD29_FT
    p95 = np.percentile(np.abs(residual), 95)
    print(
        f"\n{read.sum()} of {len(read)} soundings read. Residual ft: "
        f"mean {residual.mean():.3f}, median {np.median(residual):.3f}, "
        f"SD {residual.std():.3f}, P95 abs {p95:.3f}. "
        f"Mean without the datum step {without_datum.mean():.3f}"
    )

    assert read.sum() >= 200_000
    assert read.mean() > 0.99
    assert abs(residual.mean()) < 0.1
    assert without_datum.mean() == pytest.approx(2.73, abs=0.1)


def test_sonar_rules_out_a_grid_built_with_the_fallback(bundled, sonar):
    header, values = bundled
    lon, lat, navd88_ft = sonar
    _, fallback = misplaced(lon, lat)

    def p95(lon, lat):
        found = lakegrid.read_floor(header["grid"], values, lat, lon)
        return np.nanpercentile(np.abs(navd88_ft + NAVD88_TO_NGVD29_FT - found), 95)

    accurate_ft, fallback_ft = p95(lon, lat), p95(*fallback)
    print(f"\nP95 abs ft: accurate {accurate_ft:.3f}, fallback {fallback_ft:.3f}")

    # The survey's own cells score 0.88 when read without interpolation.
    assert accurate_ft < 1.1
    assert fallback_ft > 1.2 * accurate_ft


@pytest.mark.parametrize("level_ft", [4800.0, 4861.72, 4880.32])
def test_surface_area_matches_the_storage_table(bundled, level_ft):
    with STORAGE_TABLE.open(newline="", encoding="utf-8") as file:
        lines = [row for row in csv.reader(file) if row and row[0].isdigit()]
    table_ft = [float(row[1]) for row in lines]
    table_acres = [float(row[3]) for row in lines]
    expected = np.interp(level_ft, table_ft, table_acres)

    header, values = bundled
    grid = header["grid"]
    south = grid["north"] - np.arange(grid["rows"] + 1) * grid["dlat"]
    geod = pyproj.Geod(ellps="WGS84")
    height_m = geod.line_length([0, 0], [south[0], south[-1]]) / grid["rows"]
    width_m = np.array(
        [geod.line_length([0, grid["dlon"]], [lat, lat]) for lat in south[:-1]]
    )
    below = values <= (level_ft - grid["base_ft"]) / grid["step_ft"]
    acres = (below.sum(axis=1) * width_m).sum() * height_m / SQ_M_PER_ACRE
    print(f"\nbelow {level_ft} ft: grid {acres:.1f}, table {expected:.1f} acres")

    assert acres == pytest.approx(expected, rel=0.01)


def test_height_offset_plane_matches_the_full_chain(bundled):
    plane = bundled[0]["ellipsoid_to_datum_ft"]
    lon, lat = lake_points(bundled, 5000)
    height_m = np.full(len(lon), 1465.0)
    _, _, navd88_m = pyproj.Transformer.from_pipeline(WGS84_TO_NAVD88_M).transform(
        lon, lat, height_m, errcheck=True
    )
    full_chain_ft = navd88_m * US_SURVEY_FT_PER_M + NAVD88_TO_NGVD29_FT
    plane_ft = (
        height_m * US_SURVEY_FT_PER_M
        + plane["c"]
        + plane["per_deg_lon"] * (lon - plane["lon0"])
        + plane["per_deg_lat"] * (lat - plane["lat0"])
    )
    misfit = np.abs(plane_ft - full_chain_ft).max()
    print(f"\nlargest plane misfit {misfit:.3f} ft")

    assert misfit < 0.1
