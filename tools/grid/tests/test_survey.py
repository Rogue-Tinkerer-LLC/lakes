"""Checks of the grids against the published surveys. Needs data/raw/."""

import csv
import functools
import json
import subprocess
from pathlib import Path

import numpy as np
import pyproj
import pytest

import build
import lakegrid
import soundings

PUEBLO = build.load_settings("pueblo")
SOUNDINGS = (
    build.RAW
    / "Pueblo Reservoir 2023 - Topobathymetric Data"
    / "Original Bathymetric Data"
)
STORAGE_TABLE = build.RAW / "PuebloReservoir_PuebloDam_CO00299_2023_ACAP2_RISE.csv"

needs_pueblo = pytest.mark.skipif(
    not (build.surface_path(PUEBLO).exists() and STORAGE_TABLE.exists()),
    reason="survey files are not in data/raw/ (see tools/grid/README.md)",
)

# Stated in the survey report and in the storage table: NGVD29 = NAVD88 - 2.73 ft.
NAVD88_TO_NGVD29_FT = -2.73
US_SURVEY_FT_PER_M = 3937 / 1200
SQ_FT_PER_ACRE = 43560

GRID_TO_WGS84 = (build.LAKES / "pueblo/grid_to_wgs84.pipeline").read_text().strip()
WGS84_TO_GRID = (build.LAKES / "pueblo/wgs84_to_grid.pipeline").read_text().strip()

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


@pytest.fixture(scope="module", params=build.lake_ids())
def lake(request):
    settings = build.load_settings(request.param)
    if not build.surface_path(settings).exists():
        pytest.skip("survey is not in data/raw/ (see tools/grid/README.md)")
    return settings


@functools.cache
def built_from_survey(lake_id):
    """The grid of a lake that is not bundled, because its level is not settled."""
    lake = build.load_settings(lake_id)
    if not build.surface_path(lake).exists():
        pytest.skip("survey is not in data/raw/ (see tools/grid/README.md)")
    floor_ft, west_ft, north_ft = build.read_floor(lake)
    grid, floor_ft = build.make_grid(lake, floor_ft, west_ft, north_ft)
    grid["from_wgs84"] = build.fit_from_wgs84(lake, grid)
    values = lakegrid.encode_floor(floor_ft, grid["base_ft"], grid["step_ft"])
    return {"grid": grid}, values


def load_grid(lake):
    if "gauge" not in lake:
        return built_from_survey(lake["id"])
    return lakegrid.load(build.ASSETS / lake["id"])


@pytest.fixture(scope="module")
def any_bundled(lake):
    return load_grid(lake)


@pytest.fixture(scope="module")
def bundled():
    return lakegrid.load(build.ASSETS / "pueblo")


@pytest.fixture(scope="module")
def sonar():
    """A fixed sample of raw soundings: longitude, latitude, NAVD88 feet."""
    files = sorted(SOUNDINGS.glob("*.csv"))
    points = np.concatenate([np.loadtxt(file, delimiter=",") for file in files])
    rng = np.random.default_rng(2023)
    x, y, z = points[rng.choice(len(points), 250_000, replace=False)].T
    lon, lat = pyproj.Transformer.from_pipeline(SONAR_TO_WGS84).transform(
        x, y, errcheck=True
    )
    return lon, lat, z


def offset_m(lon, lat, other_lon, other_lat):
    return pyproj.Geod(ellps="WGS84").inv(lon, lat, other_lon, other_lat)[2]


def cells_to_wgs84(lake, grid, row, col):
    """Accurate longitude and latitude of points in cells. Whole numbers are edges."""
    return build.pipeline(lake, "grid_to_wgs84").transform(
        grid["west_ft"] + col * grid["cell_ft"],
        grid["north_ft"] - row * grid["cell_ft"],
        errcheck=True,
    )


def lake_points(bundled, count):
    """Cell centers with a floor below 4880 ft, spread over the whole lake."""
    header, values = bundled
    grid = header["grid"]
    row, col = np.nonzero(values < (4880 - grid["base_ft"]) / grid["step_ft"])
    pick = np.random.default_rng(2023).choice(len(row), count, replace=False)
    return cells_to_wgs84(PUEBLO, grid, row[pick] + 0.5, col[pick] + 0.5)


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


@needs_pueblo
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

    from_back = offset_m(lon, lat, *back)
    assert np.percentile(from_back, 99) < 0.01
    # In 1 cell in 5,000, where Pueblo's two pipelines differ.
    assert from_back.max() < 0.1
    assert from_unshifted == pytest.approx(48.3, abs=1)
    assert from_fallback == pytest.approx(1.0, abs=0.2)


def test_cells_are_never_deeper_than_the_survey(lake, any_bundled):
    if "points" in lake:
        pytest.skip("the survey is soundings")
    count = build.merged_cells(lake)
    source_ft, west_ft, north_ft = build.read_survey(lake)
    header, values = any_bundled
    grid = header["grid"]
    top = round((north_ft - grid["north_ft"]) / grid["cell_ft"] * count)
    left = round((grid["west_ft"] - west_ft) / grid["cell_ft"] * count)
    assert top % count == left % count == 0

    has_data = values != lakegrid.NODATA
    stored_ft = np.where(has_data, grid["base_ft"] + values * grid["step_ft"], np.nan)
    covered = np.zeros(values.shape, dtype=bool)
    least_ft = np.full(values.shape, np.inf)
    cut = np.zeros(values.shape, dtype=bool)
    for down in range(count):
        for right in range(count):
            part = np.full(values.shape, np.nan, dtype=source_ft.dtype)
            found = source_ft[top + down :: count, left + right :: count]
            found = found[: values.shape[0], : values.shape[1]]
            part[: found.shape[0], : found.shape[1]] = found
            covered |= ~np.isnan(part)
            cut |= part > lake["highest_floor_ft"]
            # How far the map is above this part of the survey. Below zero is deeper.
            least_ft = np.fmin(least_ft, stored_ft - part)
    above_ft = least_ft[has_data]
    print(
        f"\n{has_data.sum()} cells are {above_ft.min():.4f} to "
        f"{above_ft.max():.4f} ft above the highest survey cell in them"
    )

    # The sum of a base and steps has a residue of its own.
    assert above_ft.min() > -1e-6
    assert above_ft.max() < grid["step_ft"] + 1e-6
    # All of the survey is there, but for blocks that reach ground above the cut.
    assert np.array_equal(has_data, covered & ~cut)
    # A grid shifted by part of a survey cell, or one that lost its edge, can still be
    # never deeper. So check where it sits, and count the blocks of the whole survey.
    assert (north_ft - grid["north_ft"]) / grid["cell_ft"] == pytest.approx(
        top / count, abs=1e-5
    )
    assert (grid["west_ft"] - west_ft) / grid["cell_ft"] == pytest.approx(
        left / count, abs=1e-5
    )

    rows, cols = (-n % count for n in source_ft.shape)
    whole = np.pad(source_ft, ((0, rows), (0, cols)), constant_values=np.nan)
    blocks = whole.reshape(whole.shape[0] // count, count, -1, count)
    data = (~np.isnan(blocks)).any(axis=(1, 3))
    high = (blocks > lake["highest_floor_ft"]).any(axis=(1, 3))
    assert has_data.sum() == (data & ~high).sum()


def survey_cells(lake):
    """Random cells with a floor to keep: longitude, latitude, and the floor in feet.

    GDAL looks each one up in the survey itself, apart from how the tool reads it.
    """
    surface = str(build.surface_path(lake))
    info = json.loads(subprocess.check_output(["gdalinfo", "-json", surface]))
    west, dx, _, north, _, dy = info["geoTransform"]
    cols, rows = info["size"]
    rng = np.random.default_rng(2023)
    col, row = rng.integers(cols, size=400_000), rng.integers(rows, size=400_000)
    lines = subprocess.run(
        ["gdallocationinfo", "-valonly", surface],
        input="\n".join(f"{c} {r}" for c, r in zip(col, row, strict=True)),
        stdout=subprocess.PIPE,
        text=True,
        check=True,
    ).stdout.splitlines()
    # A blank line is a cell with no data.
    source_ft = np.array([float(line) if line else np.nan for line in lines])
    below = source_ft <= lake["highest_floor_ft"]
    per_ft = lake.get("survey_m_per_ft", 1)
    lon, lat = build.pipeline(lake, "grid_to_wgs84").transform(
        (west + (col[below] + 0.5) * dx) / per_ft,
        (north + (row[below] + 0.5) * dy) / per_ft,
        errcheck=True,
    )
    return lon, lat, source_ft[below]


def test_survey_is_never_above_the_floor_read_there(lake, any_bundled):
    if build.merged_cells(lake) == 1:
        pytest.skip("cells are the survey's own")
    lon, lat, source_ft = survey_cells(lake)
    header, values = any_bundled
    found = lakegrid.read_floor(header["grid"], values, lat, lon)
    read = ~np.isnan(found)
    above_ft = found[read] - source_ft[read]
    print(
        f"\n{read.mean():.3%} of {len(read)} survey cells have a reading, "
        f"{above_ft.min():.4f} to {above_ft.max():.2f} ft above them, "
        f"mean {above_ft.mean():.2f}"
    )

    assert len(read) >= 20_000
    # The others share a cell with ground above the cut.
    assert read.mean() > 0.99
    # The survey is printed to fewer digits than it has.
    assert above_ft.min() > -0.001


def test_clear_creek_is_read_as_its_publisher_describes_it():
    lake = build.load_settings("clear-creek")
    if not build.surface_path(lake).exists():
        pytest.skip("survey is not in data/raw/ (see tools/grid/README.md)")
    floor_ft, _, _ = build.read_survey(lake)

    # The size and the lowest and highest floor, in feet, from the metadata.
    assert floor_ft.shape == (3522, 10581)
    assert np.nanmin(floor_ft) == pytest.approx(8819.32, abs=0.01)
    assert np.nanmax(floor_ft) == pytest.approx(8915.33, abs=0.01)
    assert np.isnan(floor_ft).mean() == pytest.approx(0.431, abs=0.001)


def test_source_cells_are_read_back_rounded_up(lake, any_bundled):
    if "points" in lake:
        pytest.skip("the survey is soundings")
    if build.merged_cells(lake) > 1:
        pytest.skip("cells are merged")
    lon, lat, source_ft = survey_cells(lake)
    header, values = any_bundled
    found = lakegrid.read_floor(header["grid"], values, lat, lon)
    above_ft = found - source_ft
    # Rounded up, and the survey is printed to fewer digits than it has.
    same = (above_ft > -0.001) & (above_ft < header["grid"]["step_ft"] + 0.001)
    print(f"\n{same.mean():.3%} of {len(same)} survey cells read back rounded up")

    assert len(same) >= 30_000
    assert same.all()


def test_fitted_formula_matches_the_accurate_pipeline(lake, any_bundled):
    grid = any_bundled[0]["grid"]
    lon, lat, easting, northing = build.points_over(lake, grid, 701)  # fitted on 60
    fitted_easting, fitted_northing = lakegrid.to_grid_ft(grid, lat, lon)
    misfit_ft = np.hypot(fitted_easting - easting, fitted_northing - northing)
    print(
        f"\nmisfit ft: max {misfit_ft.max():.3f}, "
        f"P99.9 {np.percentile(misfit_ft, 99.9):.3f}"
    )

    assert misfit_ft.max() <= 0.2


@pytest.mark.skipif(
    not all((build.PROJ_GRIDS / name).exists() for name in PUEBLO["proj_grids"]),
    reason="correction grids are not in data/raw/ (see tools/grid/README.md)",
)
def test_saved_positions_match_the_accurate_pipeline():
    path = Path(__file__).parent / "pueblo_positions.json"
    for point in json.loads(path.read_text()):
        found = build.pipeline(PUEBLO, "wgs84_to_grid").transform(
            point["lon"], point["lat"], errcheck=True
        )
        expected = (point["easting_ft"], point["northing_ft"])
        assert found == pytest.approx(expected, abs=0.002)


def test_points_away_from_the_center_find_their_cell(lake, any_bundled):
    header, values = any_bundled
    grid = header["grid"]
    rng = np.random.default_rng(2023)
    row, col = np.nonzero(values != lakegrid.NODATA)
    pick = rng.choice(len(row), min(len(row), 1_000_000), replace=False)
    row, col = row[pick], col[pick]
    lon, lat = cells_to_wgs84(
        lake, grid, row + rng.random(len(row)), col + rng.random(len(col))
    )
    easting, northing = lakegrid.to_grid_ft(grid, lat, lon)
    found_row = np.floor((grid["north_ft"] - northing) / grid["cell_ft"])
    found_col = np.floor((easting - grid["west_ft"]) / grid["cell_ft"])
    right = (found_row == row) & (found_col == col)
    print(f"\n{right.mean():.2%} of random points found their own cell")

    assert right.mean() >= 0.99


@needs_pueblo
@pytest.mark.parametrize(
    ("lat", "lon", "crest_ft"),
    [
        (38.28054, -104.80025, 4865.2),  # Middle Island
        (38.27320, -104.75055, 4866.7),  # Shiprock Island
        (38.26645, -104.78497, 4864.5),  # ridge north of Peck Creek Cove
    ],
)
def test_crests_read_at_their_surveyed_height(bundled, lat, lon, crest_ft):
    header, values = bundled
    x, y = pyproj.Transformer.from_pipeline(WGS84_TO_GRID).transform(lon, lat)
    east, north = np.meshgrid(np.arange(-150, 151), np.arange(-150, 151))
    near = np.hypot(east, north) <= 150
    around = pyproj.Transformer.from_pipeline(GRID_TO_WGS84).transform(
        x + east[near], y + north[near], errcheck=True
    )
    found = lakegrid.read_floor(header["grid"], values, around[1], around[0])
    print(f"\ncrest {np.nanmax(found):.1f} ft, surveyed {crest_ft} ft")

    assert np.nanmax(found) == pytest.approx(crest_ft, abs=0.01)


@needs_pueblo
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
        f"SD {residual.std():.3f}, P95 abs {p95:.3f}, "
        f"over 1 ft above the floor shown {(residual > 1).mean():.2%}. "
        f"Mean without the datum step {without_datum.mean():.3f}"
    )

    assert read.sum() >= 200_000
    assert read.mean() > 0.99
    assert abs(residual.mean()) < 0.1
    assert (residual > 1).mean() < 0.02
    assert without_datum.mean() == pytest.approx(2.73, abs=0.1)


@needs_pueblo
def test_sonar_rules_out_a_grid_built_with_the_fallback(bundled, sonar):
    header, values = bundled
    lon, lat, navd88_ft = sonar
    _, fallback = misplaced(lon, lat)

    def p95(lon, lat):
        found = lakegrid.read_floor(header["grid"], values, lat, lon)
        return np.nanpercentile(np.abs(navd88_ft + NAVD88_TO_NGVD29_FT - found), 95)

    accurate_ft, fallback_ft = p95(lon, lat), p95(*fallback)
    print(f"\nP95 abs ft: accurate {accurate_ft:.3f}, fallback {fallback_ft:.3f}")

    assert accurate_ft < 0.9
    assert fallback_ft > 1.2 * accurate_ft


@needs_pueblo
@pytest.mark.parametrize("level_ft", [4800.0, 4861.72, 4880.32])
def test_surface_area_matches_the_storage_table(bundled, level_ft):
    with STORAGE_TABLE.open(newline="", encoding="utf-8") as file:
        lines = [row for row in csv.reader(file) if row and row[0].isdigit()]
    table_ft = [float(row[1]) for row in lines]
    table_acres = [float(row[3]) for row in lines]
    expected = np.interp(level_ft, table_ft, table_acres)

    header, values = bundled
    grid = header["grid"]
    below = values <= (level_ft - grid["base_ft"]) / grid["step_ft"]
    acres = below.sum() * grid["cell_ft"] ** 2 / SQ_FT_PER_ACRE
    print(f"\nbelow {level_ft} ft: grid {acres:.1f}, table {expected:.1f} acres")

    assert acres == pytest.approx(expected, rel=0.01)


@pytest.mark.parametrize(
    ("lake_id", "level_ft", "table_acres"),
    [
        # From the area tables in Reclamation's reports, in the gauge's own datum.
        ("shadow-mountain", 8365.0, 1257.93),
        ("shadow-mountain", 8367.0, 1304.65),
        ("blue-mesa", 7430.0, 4413),
        ("blue-mesa", 7519.4, 9219),
        ("navajo", 6010.0, 8261),
        ("navajo", 6085.0, 15773),
        # From table 1 of the U.S. Geological Survey's map, in NAVD88.
        ("clear-creek", 8870.0, 292),
        ("clear-creek", 8881.2, 382),
    ],
)
def test_surface_area_matches_the_report(lake_id, level_ft, table_acres):
    header, values = load_grid(build.load_settings(lake_id))
    grid = header["grid"]
    below = values <= (level_ft - grid["base_ft"]) / grid["step_ft"]
    acres = below.sum() * grid["cell_ft"] ** 2 / SQ_FT_PER_ACRE
    print(f"\n{lake_id} below {level_ft} ft: {acres:.1f}, report {table_acres} acres")

    assert acres == pytest.approx(table_acres, rel=0.01)


def test_bundled_surveys_still_build_the_same_grid(lake):
    if "gauge" not in lake:
        pytest.skip("the lake is not bundled")
    header, values = lakegrid.load(build.ASSETS / lake["id"])

    built, built_values = build.make_asset(lake, *build.read_floor(lake))
    built["grid"]["from_wgs84"] = build.fit_from_wgs84(lake, built["grid"])

    assert built == header
    assert np.array_equal(built_values, values)


@pytest.fixture(scope="module", params=["lake-isabel", "pinewood"])
def sounded(request):
    """The settings of a lake surveyed in lines, its soundings, and its shore."""
    lake = build.load_settings(request.param)
    if not build.surface_path(lake).exists():
        pytest.skip("survey is not in data/raw/ (see tools/grid/README.md)")
    return lake, *soundings.read_survey(build.surface_path(lake), lake["points"])


def floor_above(lake, floor_ft, west_ft, north_ft, points):
    """How far the grid is above each sounding in feet, NaN for no reading."""
    row = np.floor((north_ft - points[:, 1]) / lake["cell_ft"]).astype(int)
    col = np.floor((points[:, 0] - west_ft) / lake["cell_ft"]).astype(int)
    rows, cols = floor_ft.shape
    inside = (row >= 0) & (row < rows) & (col >= 0) & (col < cols)
    found = floor_ft[np.where(inside, row, 0), np.where(inside, col, 0)]
    found = np.where(inside & (found <= lake["highest_floor_ft"]), found, np.nan)
    return found - (points[:, 2] + lake["points"].get("to_datum_ft", 0))


def test_no_cell_is_deeper_than_a_sounding_in_it(sounded):
    lake, points, _ = sounded
    header, values = load_grid(lake)
    grid = header["grid"]
    has_data = values != lakegrid.NODATA
    floor_ft = np.where(has_data, grid["base_ft"] + values * grid["step_ft"], np.nan)
    above_ft = floor_above(lake, floor_ft, grid["west_ft"], grid["north_ft"], points)
    read = ~np.isnan(above_ft)
    print(
        f"\n{lake['id']}: {read.sum()} of {len(read)} soundings have a reading, "
        f"{above_ft[read].min():.4f} to {above_ft[read].max():.2f} ft above them"
    )

    assert read.sum() > 19_000
    # The sum of a base and steps has a residue of its own.
    assert above_ft[read].min() > -1e-6


def test_soundings_left_out_are_rarely_below_the_floor(sounded):
    lake, points, rings = sounded
    # Stretches of 60 along the boat's track. A sounding left out alone has another a
    # few feet away, and says nothing about the gap between two lines.
    stretch = np.arange(len(points)) // 60
    count = stretch[-1] + 1
    hidden = np.random.default_rng(2012).choice(count, count // 5, replace=False)
    left_out = np.isin(stretch, hidden)

    grid = build.grid_soundings(lake, points[~left_out], rings)
    above_ft = floor_above(lake, *grid, points[left_out])
    read = ~np.isnan(above_ft)
    too_deep = (above_ft[read] < -1).mean()
    print(
        f"\n{lake['id']}: {read.mean():.1%} of {len(read)} soundings left out have a "
        f"reading. {too_deep:.2%} read over 1 ft too deep, {-above_ft[read].min():.1f} "
        f"ft at most. The floor is {above_ft[read].mean():.2f} ft above them on average"
    )

    assert read.mean() > 0.7
    # Ten other choices of stretches gave 0.12% to 0.82% at Lake Isabel, and 0% to
    # 0.46% at Pinewood.
    assert too_deep < 0.01


@pytest.mark.parametrize(
    ("lake_id", "least", "most"),
    [
        ("lake-isabel", 0, 0.005),
        # Mostly the roped-off area at the outlet, up to 204 ft from any sounding.
        ("pinewood", 0.03, 0.06),
    ],
)
def test_share_of_the_lake_with_no_data(lake_id, least, most):
    lake = build.load_settings(lake_id)
    if not build.surface_path(lake).exists():
        pytest.skip("survey is not in data/raw/ (see tools/grid/README.md)")
    header, values = load_grid(lake)
    points = lake["points"]
    shore = soundings.read_rings(
        build.surface_path(lake), points["shore_layer"], points["shore_ft"]
    )
    grid = header["grid"]
    corner = (grid["west_ft"], grid["north_ft"])
    in_cells = [(ring[:, :2] - corner) * (1, -1) / grid["cell_ft"] for ring in shore]
    inside = soundings.inside_shore(in_cells, values.shape)
    has_data = values != lakegrid.NODATA
    empty = (inside & ~has_data).sum() / inside.sum()
    print(f"\n{lake_id}: {empty:.1%} of the cells inside the shore have no data")

    assert not (has_data & ~inside).any()
    assert least <= empty <= most


@pytest.mark.parametrize(
    ("lake_id", "level_ft", "table_acres"),
    [
        # From Reclamation's tables for the survey, in the datum of the grid.
        ("lake-isabel", 8460.0, 22.99),
        ("lake-isabel", 8476.0, 34.03),
        ("pinewood", 6566.5, 58.2),
        ("pinewood", 6576.5, 88.9),
    ],
)
def test_lake_made_from_soundings_is_a_little_small(lake_id, level_ft, table_acres):
    header, values = load_grid(build.load_settings(lake_id))
    grid = header["grid"]
    below = values <= round((level_ft - grid["base_ft"]) / grid["step_ft"])
    acres = below.sum() * grid["cell_ft"] ** 2 / SQ_FT_PER_ACRE
    print(f"\n{lake_id} below {level_ft} ft: {acres:.1f}, report {table_acres} acres")

    # The floor is ~3 ft above a plain surface on average, so the lake has the area that
    # the tables give about that far down. They lose up to 15% in 4 ft here.
    assert 0.85 * table_acres < acres < table_acres


def test_sample_points_can_be_made_for_soundings(sounded):
    lake = sounded[0]
    header, values = load_grid(lake)

    vectors = build.make_vectors(lake, header["grid"], values)

    readings = [vector["floor_ft"] for vector in vectors]
    assert readings.count(None) >= 10
    assert len(readings) - readings.count(None) >= 40


@needs_pueblo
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
