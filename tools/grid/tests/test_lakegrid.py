"""Checks that need nothing but the repository and the GDAL tools."""

import gzip
import hashlib
import json
import re
import shutil
import subprocess
import zipfile
from pathlib import Path

import numpy as np
import pyproj
import pytest

import build
import lakegrid

GRID = {
    # One foot cells and one foot to a degree, the first centered on (10, 20).
    "west_ft": -0.5,
    "north_ft": 0.5,
    "cell_ft": 1.0,
    "base_ft": 100.0,
    "step_ft": 0.1,
    "from_wgs84": {
        "lon0": 20.0,
        "lat0": 10.0,
        "easting_ft": [0, 1, 0, 0, 0, 0],
        "northing_ft": [0, 0, 1, 0, 0, 0],
    },
}
# Floors of 100, 110, 120 over 130, 140, no data.
VALUES = np.array([[0, 100, 200], [300, 400, 65535]], dtype="<u2")


PUEBLO = build.load_settings("pueblo")

needs_gdal = pytest.mark.skipif(
    not shutil.which("gdalinfo"), reason="GDAL is not installed"
)


@pytest.fixture(scope="module", params=build.lake_ids())
def lake(request):
    return build.load_settings(request.param)


@pytest.fixture(scope="module")
def bundled(lake):
    if "gauge" not in lake:
        assert not (build.ASSETS / lake["id"]).exists()
        pytest.skip("the lake has settings for its grid only, so it is not bundled")
    return lakegrid.load(build.ASSETS / lake["id"])


def read(lat, lon):
    return lakegrid.read_floor(GRID, VALUES, lat, lon).item()


@pytest.fixture
def write_survey(tmp_path, monkeypatch):
    """Puts a survey in an empty data/raw/, and returns the settings that read it."""
    monkeypatch.setattr(build, "RAW", tmp_path)

    def write(floors, nodata, west, north, cell):
        # ENVI takes the plain bytes of the array.
        floors.tofile(tmp_path / "survey")
        rows, cols = floors.shape
        data_type = {"<f4": 4, "<f8": 5}[floors.dtype.str]
        (tmp_path / "survey.hdr").write_text(
            f"ENVI\nsamples = {cols}\nlines = {rows}\nbands = 1\n"
            f"data type = {data_type}\nbyte order = 0\n"
            f"data ignore value = {nodata!r}\n"
        )
        corners = [west, north, west + cols * cell, north - rows * cell]
        subprocess.run(
            ["gdal_translate", "-q", "-a_ullr", *map(repr, corners)]
            + [str(tmp_path / "survey"), str(tmp_path / "survey.tif")],
            check=True,
        )
        return PUEBLO | {"surface": "survey.tif"}

    return write


def test_encode_rounds_to_the_step_and_marks_no_data():
    floor_ft = np.array([[4700.0, 4751.46], [np.nan, 4900.0]])

    values = lakegrid.encode_floor(floor_ft, 4700.0, 0.1)

    assert values.tolist() == [[0, 515], [65535, 2000]]


@pytest.mark.parametrize("floor_ft", [4699.0, 4700.0 + 6553.5])
def test_encode_rejects_what_does_not_fit(floor_ft):
    with pytest.raises(ValueError):
        lakegrid.encode_floor(np.array([[floor_ft]]), 4700.0, 0.1)


def test_written_files_load_back(tmp_path):
    header = {"grid": {"file": "floor.gz", "rows": 2, "cols": 3}}
    (tmp_path / "lake.json").write_text(json.dumps(header))
    (tmp_path / "floor.gz").write_bytes(lakegrid.pack(VALUES))

    loaded_header, loaded_values = lakegrid.load(tmp_path)

    assert loaded_header == header
    assert np.array_equal(loaded_values, VALUES)


def test_packed_layout_is_the_documented_one():
    none = lakegrid.NODATA
    values = np.array(
        [[none, 7, 8, none, 9], [none] * 5, [5, none, none, none, none]], dtype="<u2"
    )

    raw = gzip.decompress(lakegrid.pack(values))

    assert np.frombuffer(raw, "<u4", 11).tolist() == [
        *(0, 2, 2, 3),  # first run of each row, then the number of runs
        *(1, 4, 0),  # first column of each run
        *(0, 2, 3, 4),  # first value of each run, then the number of values
    ]
    assert np.frombuffer(raw, "<u2", offset=44).tolist() == [7, 8, 9, 5]
    assert np.array_equal(lakegrid.unpack(gzip.compress(raw), 3, 5), values)


def test_unpack_rejects_missing_values():
    raw = gzip.decompress(lakegrid.pack(VALUES))

    with pytest.raises(ValueError, match="holds 4 values, expected 5"):
        lakegrid.unpack(gzip.compress(raw[:-2]), 2, 3)


def test_packed_bytes_carry_no_time_or_name():
    packed = lakegrid.pack(VALUES)

    assert packed == lakegrid.pack(VALUES)
    assert packed[3] == 0  # flags: no file name
    assert packed[4:8] == bytes(4)  # modification time


def test_exact_cell_centers():
    assert read(10.0, 20.0) == pytest.approx(100.0)
    assert read(9.0, 21.0) == pytest.approx(140.0)
    assert np.isnan(read(9.0, 22.0))


def test_to_grid_ft_evaluates_every_term():
    fit = {
        "lon0": 10,
        "lat0": 20,
        "easting_ft": [1, 2, 3, 4, 5, 6],
        "northing_ft": [6, 5, 4, 3, 2, 1],
    }

    easting, northing = lakegrid.to_grid_ft({"from_wgs84": fit}, 23, 12)

    assert easting.item() == 1 + 4 + 9 + 16 + 30 + 54
    assert northing.item() == 6 + 10 + 12 + 12 + 12 + 9


def test_reads_the_cell_the_point_is_in():
    assert read(9.6, 20.4) == pytest.approx(100.0)
    assert read(9.6, 20.6) == pytest.approx(110.0)
    assert read(9.4, 20.4) == pytest.approx(130.0)
    assert read(9.4, 21.4) == pytest.approx(140.0)


def test_cell_without_data_gives_no_reading():
    assert np.isnan(read(9.4, 21.6))


def test_outside_the_grid():
    assert read(10.4, 20.0) == pytest.approx(100.0)
    assert read(10.0, 19.6) == pytest.approx(100.0)
    assert read(10.0, 22.4) == pytest.approx(120.0)
    assert read(8.6, 20.0) == pytest.approx(130.0)
    for lat, lon in [(10.6, 20.0), (10.0, 19.4), (10.0, 22.6), (8.4, 20.0)]:
        assert np.isnan(read(lat, lon))


def test_asset_is_cut_and_trimmed():
    floor_ft = np.full((5, 6), np.nan)
    floor_ft[0, 0] = 4900.01
    floor_ft[2, 1] = 4900.0
    floor_ft[3, 4] = 4751.96

    header, values = build.make_asset(PUEBLO, floor_ft, 1000.0, 9000.0)

    grid = header["grid"]
    assert (grid["rows"], grid["cols"]) == values.shape == (2, 4)
    assert (grid["west_ft"], grid["north_ft"]) == (1005.0, 8990.0)
    assert values[0, 0] == 2000
    assert values[1, 3] == 520
    assert (values != lakegrid.NODATA).sum() == 2
    assert header["level_ft"] == {"min": 4751.9, "max": 4898.7}


def test_asset_takes_its_cells_and_base_from_the_settings():
    lake = PUEBLO | {
        "id": "other",
        "cell_ft": 10.0,
        "base_ft": 7100.0,
        "highest_floor_ft": 7521.0,
        "max_level_ft": 7520.0,
    }
    floor_ft = np.full((3, 3), np.nan)
    floor_ft[0, 0] = 7521.5
    floor_ft[2, 1] = 7200.0

    header, values = build.make_asset(lake, floor_ft, 1000.0, 9000.0)

    grid = header["grid"]
    assert header["id"] == "other"
    assert (grid["west_ft"], grid["north_ft"]) == (1010.0, 8980.0)
    assert (grid["cell_ft"], grid["base_ft"]) == (10.0, 7100.0)
    assert values.tolist() == [[1000]]
    assert header["level_ft"] == {"min": 7200.0, "max": 7520.0}


def test_lake_can_set_its_lowest_level_above_its_floor():
    lake = PUEBLO | {"min_level_ft": 4800.0}

    header, values = build.make_asset(lake, np.array([[4751.96]]), 0.0, 0.0)

    assert header["level_ft"] == {"min": 4800.0, "max": 4898.7}
    # The floor below it stays.
    assert values.tolist() == [[520]]


@needs_gdal
def test_positions_in_meters_are_read_in_feet(write_survey):
    floors = np.array([[8830.0, 8831.0]], dtype="<f4")
    lake = write_survey(floors, -9999.0, 304.8, 3048.0, 0.3048)
    lake |= {"cell_ft": 5.0, "survey_cell_ft": 1.0}

    with pytest.raises(SystemExit):
        build.read_survey(lake)
    with pytest.raises(SystemExit):
        build.read_survey(lake | {"survey_m_per_ft": 1200 / 3937})

    floor_ft, west_ft, north_ft = build.read_survey(lake | {"survey_m_per_ft": 0.3048})
    assert (west_ft, north_ft) == pytest.approx((1000.0, 10000.0))
    # Only positions are converted. The floors are in feet already.
    assert floor_ft.tolist() == [[8830.0, 8831.0]]


@needs_gdal
@pytest.mark.parametrize("turn", [(0.5, 0.5), (0.5, 0.0), (0.0, 0.5)])
def test_survey_that_is_not_north_up_is_refused(write_survey, turn):
    floors = np.full((2, 2), 4750.5, dtype="<f4")
    lake = write_survey(floors, -9999.0, 1000.0, 9000.0, 5.0)
    turned = build.RAW / "turned.vrt"
    subprocess.run(
        ["gdal_translate", "-q", str(build.surface_path(lake)), str(turned)],
        check=True,
    )
    transform = f"1000, 5, {turn[0]}, 9000, {turn[1]}, -5"
    text, count = re.subn(
        "(<GeoTransform>).*(</GeoTransform>)",
        rf"\g<1>{transform}\2",
        turned.read_text(),
    )
    assert count == 1
    turned.write_text(text)

    with pytest.raises(SystemExit, match="north"):
        build.read_survey(lake | {"surface": "turned.vrt"})


@needs_gdal
@pytest.mark.parametrize(
    ("dtype", "nodata"),
    [("<f4", float(np.finfo("f4").min)), ("<f8", 1.79e308)],
)
def test_survey_says_which_cells_have_no_data(write_survey, dtype, nodata):
    floors = np.array([[4750.5, nodata], [nodata, 4751.5]], dtype=dtype)
    lake = write_survey(floors, nodata, 1000.0, 9000.0, 5.0)

    floor_ft, west_ft, north_ft = build.read_survey(lake)

    assert (west_ft, north_ft) == (1000.0, 9000.0)
    assert np.array_equal(
        floor_ft, [[4750.5, np.nan], [np.nan, 4751.5]], equal_nan=True
    )


@needs_gdal
def test_no_floor_of_a_64_bit_survey_is_rounded_down(write_survey):
    # In 32 bits this is 8830.0996, which would be stored as 8830.1.
    floors = np.full((2, 2), 8830.10001)
    lake = write_survey(floors, 1.79e308, 1000.0, 9000.0, 5.0)

    floor_ft, _, _ = build.read_survey(lake)
    values = lakegrid.encode_floor(build.merge_cells(floor_ft, 2), 8800.0, 0.1)

    assert values.tolist() == [[302]]


def test_merged_cells_take_the_highest_floor():
    none = np.nan
    floor_ft = np.array(
        [
            [1.0, 2.0, 7.0, none, 5.0],
            [4.0, 3.0, none, none, 6.0],
            [8.0, 8.5, none, none, 9.0],
        ],
        dtype="<f4",
    )

    merged = build.merge_cells(floor_ft, 2)

    # The last row and column have only part of a block.
    assert merged == pytest.approx(
        np.array([[4.0, 7.0, 6.0], [8.5, none, 9.0]]), nan_ok=True
    )


def test_merged_cells_are_rounded_up_to_the_step():
    floor_ft = np.array([[5731.51, 5731.0], [5731.0, 5731.0]])
    exact = np.full((2, 2), 6085.3)

    assert build.merge_cells(floor_ft, 2).item() == 5731.6
    assert build.merge_cells(exact, 2).item() == 6085.3


def test_asset_tells_of_merged_cells_only():
    floor_ft = np.array([[4800.0]])
    merged = PUEBLO | {"cell_ft": 10.0, "survey_cell_ft": 5.0}

    header, _ = build.make_asset(merged, floor_ft, 0.0, 0.0)
    assert header["grid"]["survey_cell_ft"] == 5.0

    header, _ = build.make_asset(PUEBLO, floor_ft, 0.0, 0.0)
    assert "survey_cell_ft" not in header["grid"]

    with pytest.raises(SystemExit):
        build.merged_cells(PUEBLO | {"cell_ft": 10.0, "survey_cell_ft": 4.0})


def test_asset_tells_of_soundings_only():
    floor_ft = np.array([[4800.0]])
    sounded = PUEBLO | {"points": {"longest_edge_ft": 125.0}}

    header, _ = build.make_asset(sounded, floor_ft, 0.0, 0.0)
    assert header["grid"]["longest_edge_ft"] == 125.0

    header, _ = build.make_asset(PUEBLO, floor_ft, 0.0, 0.0)
    assert "longest_edge_ft" not in header["grid"]


def test_asset_tells_of_a_fast_lake_only():
    floor_ft = np.array([[4800.0]])

    header, _ = build.make_asset(PUEBLO | {"fast_fall_ft": 1.5}, floor_ft, 0.0, 0.0)
    assert header["fast_fall_ft"] == 1.5

    header, _ = build.make_asset(PUEBLO, floor_ft, 0.0, 0.0)
    assert "fast_fall_ft" not in header


@needs_gdal
def test_no_floor_of_an_unmerged_survey_is_rounded_down(write_survey):
    # On both sides of a half step, and on a step.
    floors = np.array([[4750.52, 4750.58], [4750.5, 4750.55]], dtype="<f4")
    lake = write_survey(floors, -9999.0, 1000.0, 9000.0, 5.0)

    _, values = build.make_asset(lake, *build.read_floor(lake))

    stored_ft = lake["base_ft"] + values * build.STEP_FT
    expected = np.array([[4750.6, 4750.6], [4750.5, 4750.6]])
    assert stored_ft == pytest.approx(expected, abs=1e-6)


@pytest.mark.parametrize("count", [1, 2])
def test_floor_on_a_step_is_not_raised(count):
    # A sum can have a residue, and be a hair over the step.
    steps = np.arange(83000, 89000)
    floor_ft = np.repeat(steps / 10 + 1e-9, count)[None]

    found = build.merge_cells(floor_ft, count)

    assert np.array_equal(np.rint(found[0] * 10), steps)


def test_bundled_header_matches_the_settings(lake, bundled):
    header, _ = bundled
    # Built from one cell, so only the grid and a lowest level of the floor's differ.
    one_cell = np.array([[lake["base_ft"] + 1]])
    written, _ = build.make_asset(lake, one_cell, 0.0, 0.0)

    assert list(header) == list(written)
    for key in written.keys() - {"grid", "level_ft"}:
        assert header[key] == written[key], key
    assert header["level_ft"]["max"] == written["level_ft"]["max"]
    for key in ("survey_cell_ft", "longest_edge_ft"):
        assert header["grid"].get(key) == written["grid"].get(key), key
    for key in ("file", "cell_ft", "base_ft", "step_ft", "highest_floor_ft"):
        assert header["grid"][key] == written["grid"][key], key


def test_bundled_gauge_can_be_looked_up(lake, bundled):
    header, _ = bundled
    gauge = header["gauge"]

    assert header["level_max_age_hours"] > 0
    # The most that 3 days have held. Only Pinewood is read every 5 minutes.
    most = 864 if lake["id"] == "pinewood" else 288
    assert 0 < gauge["min_readings"] < most
    assert gauge["max_jump_ft"] > 0
    assert gauge["sources"]
    for source in gauge["sources"]:
        assert source["station"]
        assert source["kind"] in ("usgs", "state", "usace")
        assert ("parameter" in source) == (source["kind"] == "usgs")
        assert ("office" in source) == (source["kind"] == "usace")
        assert source["kind"] == "state" or "from_usgs" not in source
        # A level is over the zero of the gauge that reads it.
        assert source.get("zero_ft", 0) < header["level_ft"]["min"]


def test_bundled_grid_agrees_with_its_header(lake, bundled):
    header, values = bundled
    grid = header["grid"]
    valid = values != lakegrid.NODATA
    floor_ft = grid["base_ft"] + values[valid] * grid["step_ft"]

    if "min_level_ft" in lake:
        assert floor_ft.min() < header["level_ft"]["min"] == lake["min_level_ft"]
    else:
        assert 0 <= floor_ft.min() - header["level_ft"]["min"] < 0.15
    assert header["level_ft"]["max"] <= lake["highest_floor_ft"]
    assert floor_ft.max() <= lake["highest_floor_ft"] + 1e-6
    for edge in (valid[0], valid[-1], valid[:, 0], valid[:, -1]):
        assert edge.any()


def test_vectors_match_the_bundled_grid(lake, bundled):
    header, values = bundled
    path = build.LAKES / lake["id"] / "vectors.json"
    vectors = json.loads(path.read_text())

    lat = [vector["lat"] for vector in vectors]
    lon = [vector["lon"] for vector in vectors]
    readings = [vector["floor_ft"] for vector in vectors]
    expected = np.array(readings, dtype="f8")
    found = lakegrid.read_floor(header["grid"], values, lat, lon)
    assert found == pytest.approx(expected, abs=0.01, nan_ok=True)
    assert readings.count(None) >= 10
    assert len(readings) - readings.count(None) >= 40


def exact_positions(lake, grid):
    """Longitude, latitude, easting, and northing from the exact conversion."""
    if "proj_grids" not in lake:
        return build.points_over(lake, grid, 101)
    # Pueblo's conversion needs correction grids that are not in the repository, so
    # these are saved from it. test_survey.py checks them where the grids are.
    path = Path(__file__).parent / f"{lake['id']}_positions.json"
    points = json.loads(path.read_text())
    return tuple(
        np.array([point[key] for point in points])
        for key in ("lon", "lat", "easting_ft", "northing_ft")
    )


def test_fitted_formula_matches_the_exact_conversion(lake, bundled):
    grid = bundled[0]["grid"]
    lon, lat, easting, northing = exact_positions(lake, grid)
    fitted_easting, fitted_northing = lakegrid.to_grid_ft(grid, lat, lon)
    misfit_ft = np.hypot(fitted_easting - easting, fitted_northing - northing).max()
    print(f"\n{lake['id']}: largest misfit {misfit_ft:.5f} ft")

    # The points reach past every edge of the grid.
    east_ft = grid["west_ft"] + grid["cols"] * grid["cell_ft"]
    south_ft = grid["north_ft"] - grid["rows"] * grid["cell_ft"]
    assert easting.min() < grid["west_ft"] < east_ft < easting.max()
    assert northing.min() < south_ft < grid["north_ft"] < northing.max()
    # 4% of the smallest cell. Pueblo's is 0.155 ft over a finer lattice.
    assert misfit_ft <= 0.2


@pytest.mark.parametrize(
    ("lake_id", "epsg", "easting", "northing"),
    [
        ("shadow-mountain", 6430, 2904234, 1326450),
        ("blue-mesa", 6428, 2519802, 1231933),
        ("navajo", 6533, 2830169, 2157324),
        ("clear-creek", 6342, 1282000, 14172000),
        ("lake-isabel", 6432, 3128900, 1480200),
        ("pinewood", 6430, 3060000, 1375000),
    ],
)
def test_nad83_conversions_match_epsg(lake_id, epsg, easting, northing):
    # Both datums are NAD83(2011), so this one has no datum step.
    to_nad83 = pyproj.Transformer.from_crs(epsg, 6318, always_xy=True)
    # Pueblo's step from there to WGS84.
    pueblo = (build.LAKES / "pueblo/grid_to_wgs84.pipeline").read_text().strip()
    to_wgs84 = pyproj.Transformer.from_pipeline(
        "+proj=pipeline +step +proj=unitconvert +xy_in=deg +xy_out=rad "
        "+step +proj=cart" + pueblo.split("+step +proj=cart", 1)[1]
    )
    lake = build.load_settings(lake_id)
    per_ft = lake.get("survey_m_per_ft", 1)
    expected = to_wgs84.transform(
        *to_nad83.transform(easting * per_ft, northing * per_ft)
    )

    found = build.pipeline(lake, "grid_to_wgs84").transform(easting, northing)
    back = build.pipeline(lake, "wgs84_to_grid").transform(*found)

    assert found == pytest.approx(expected, abs=1e-9)  # 0.1 mm
    assert back == pytest.approx((easting, northing), abs=0.001)


def test_vectors_do_not_need_an_empty_row(monkeypatch):
    header, values = lakegrid.load(build.ASSETS / "pueblo")
    values = values[(values != lakegrid.NODATA).any(axis=1)]
    # Pueblo's own conversion needs files that are not in the repository.
    same = pyproj.Transformer.from_pipeline("+proj=noop")
    monkeypatch.setattr(build, "pipeline", lambda lake, name: same)

    assert build.make_vectors(PUEBLO, header["grid"], values)


def test_vectors_do_not_need_a_floor_at_the_cut(monkeypatch):
    header, values = lakegrid.load(build.ASSETS / "pueblo")
    same = pyproj.Transformer.from_pipeline("+proj=noop")
    monkeypatch.setattr(build, "pipeline", lambda lake, name: same)
    # Soundings can stop well short of the highest floor to keep.
    lake = PUEBLO | {"highest_floor_ft": PUEBLO["highest_floor_ft"] + 5}

    assert build.make_vectors(lake, header["grid"], values)


def test_lake_without_a_gauge_is_not_built(monkeypatch):
    settings = {key: value for key, value in PUEBLO.items() if key != "gauge"}
    monkeypatch.setattr("sys.argv", ["build.py", "pueblo"])
    monkeypatch.setattr(build, "load_settings", lambda lake_id: settings)
    monkeypatch.setattr(build, "fetch", lambda lake: pytest.fail("went on"))

    with pytest.raises(SystemExit, match="grid only"):
        build.main()


def test_download_keeps_only_a_file_with_the_right_hash(tmp_path):
    source = tmp_path / "source"
    source.write_bytes(b"survey")
    sha256 = hashlib.sha256(b"survey").hexdigest()
    target = tmp_path / "raw/target"

    with pytest.raises(SystemExit):
        build.download(source.as_uri(), target, "0" * 64)
    assert not target.exists()

    build.download(source.as_uri(), target, sha256)
    assert target.read_bytes() == b"survey"

    source.unlink()
    build.download(source.as_uri(), target, sha256)  # present, so not fetched again


@pytest.fixture
def archived(tmp_path, monkeypatch):
    """The settings of a made-up survey that is downloaded, but not unpacked."""
    monkeypatch.setattr(build, "RAW", tmp_path)
    archive_path = tmp_path / "lake/survey.zip"
    archive_path.parent.mkdir()
    with zipfile.ZipFile(archive_path, "w") as archive:
        archive.writestr("survey.gdb/shore", b"shore points")
        archive.writestr("survey.gdb/soundings", b"soundings")
    return {
        "surface": "lake/unpacked/survey.gdb",
        "download": {
            "url": (tmp_path / "not-there").as_uri(),
            "sha256": hashlib.sha256(archive_path.read_bytes()).hexdigest(),
            "file": "lake/survey.zip",
            "unpack_to": "lake/unpacked",
        },
    }


def unpacked_files(lake):
    folder = build.surface_path(lake)
    return {path.name: path.read_bytes() for path in folder.iterdir()}


WHOLE = {"shore": b"shore points", "soundings": b"soundings"}


def test_interrupted_unpack_leaves_no_survey(archived, monkeypatch):
    def interrupted(archive, folder):
        archive.extract("survey.gdb/shore", folder)
        raise KeyboardInterrupt

    with monkeypatch.context() as patch:
        patch.setattr(zipfile.ZipFile, "extractall", interrupted)
        with pytest.raises(KeyboardInterrupt):
            build.fetch(archived)
    assert not build.surface_path(archived).exists()

    build.fetch(archived)
    assert unpacked_files(archived) == WHOLE
    assert sorted(path.name for path in (build.RAW / "lake").iterdir()) == [
        "survey.zip",
        "unpacked",
    ]


@pytest.mark.parametrize(
    "found",
    [
        {"shore": b"shore points"},
        {"shore": b"shore", "soundings": b"soundings"},
        {"shore": b"shore \0\0\0\0\0\0", "soundings": b"soundings"},
    ],
    ids=["missing file", "short file", "right size"],
)
def test_partial_survey_is_unpacked_again(archived, found):
    folder = build.surface_path(archived)
    folder.mkdir(parents=True)
    for name, data in found.items():
        (folder / name).write_bytes(data)

    build.fetch(archived)

    assert unpacked_files(archived) == WHOLE


def test_whole_survey_is_not_unpacked_again(archived, monkeypatch):
    build.fetch(archived)
    monkeypatch.setattr(
        zipfile.ZipFile, "extractall", lambda *args: pytest.fail("unpacked again")
    )

    build.fetch(archived)


def test_survey_that_cannot_be_checked_is_not_used(archived):
    build.fetch(archived)
    archive_path = build.RAW / archived["download"]["file"]

    archive_path.write_bytes(b"another archive")
    with pytest.raises(SystemExit, match="SHA-256"):
        build.fetch(archived)

    archive_path.unlink()
    with pytest.raises(SystemExit, match="cannot be checked"):
        build.fetch(archived)


def test_navajo_survey_is_unpacked_where_it_is_read(tmp_path, monkeypatch):
    monkeypatch.setattr(build, "RAW", tmp_path)
    lake = build.load_settings("navajo")
    archive_path = tmp_path / lake["download"]["file"]
    archive_path.parent.mkdir()
    # The files of the real one are not in a folder of their own either.
    with zipfile.ZipFile(archive_path, "w") as archive:
        archive.writestr("hdr.adf", b"header")
        archive.writestr("w001001.adf", b"floors")
    lake["download"]["sha256"] = hashlib.sha256(archive_path.read_bytes()).hexdigest()

    build.fetch(lake)

    assert unpacked_files(lake) == {"hdr.adf": b"header", "w001001.adf": b"floors"}
