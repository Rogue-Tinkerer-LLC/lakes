"""Checks that need nothing but the repository."""

import gzip
import hashlib
import json

import numpy as np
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


@pytest.fixture(scope="module")
def bundled():
    return lakegrid.load(build.ASSETS)


def read(lat, lon):
    return lakegrid.read_floor(GRID, VALUES, lat, lon).item()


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


def test_asset_is_cut_at_4900_ft_and_trimmed():
    floor_ft = np.full((5, 6), np.nan)
    floor_ft[0, 0] = 4900.01
    floor_ft[2, 1] = 4900.0
    floor_ft[3, 4] = 4751.96

    header, values = build.make_asset(floor_ft, 1000.0, 9000.0)

    grid = header["grid"]
    assert (grid["rows"], grid["cols"]) == values.shape == (2, 4)
    assert (grid["west_ft"], grid["north_ft"]) == (1005.0, 8990.0)
    assert values[0, 0] == 2000
    assert values[1, 3] == 520
    assert (values != lakegrid.NODATA).sum() == 2
    assert header["level_ft"] == {"min": 4751.9, "max": 4898.7}


def test_bundled_header(bundled):
    header, _ = bundled

    assert list(header) == [
        "format",
        "id",
        "name",
        "source",
        "horizontal_datum",
        "vertical_datum",
        "grid",
        "level_ft",
        "ellipsoid_to_datum_ft",
        "msl_to_datum_ft",
        "magnetic_declination_deg",
        "magnetic_declination_date",
    ]
    assert header["format"] == 3
    assert header["id"] == "pueblo"
    grid = header["grid"]
    assert grid["cell_ft"] == 5.0
    assert (grid["base_ft"], grid["step_ft"]) == (4700.0, 0.1)


def test_declination_is_written_and_bundled(bundled):
    written, _ = build.make_asset(np.array([[4800.0]]), 0.0, 0.0)

    for header in (written, bundled[0]):
        assert header["magnetic_declination_deg"] == 7.24  # east is positive
        assert header["magnetic_declination_date"] == "2026-12-27"


def test_bundled_grid_agrees_with_its_header(bundled):
    header, values = bundled
    grid = header["grid"]
    valid = values != lakegrid.NODATA
    floor_ft = grid["base_ft"] + values[valid] * grid["step_ft"]

    assert 0 <= floor_ft.min() - header["level_ft"]["min"] < 0.15
    assert floor_ft.max() <= 4900.0
    for edge in (valid[0], valid[-1], valid[:, 0], valid[:, -1]):
        assert edge.any()


def test_vectors_match_the_bundled_grid(bundled):
    header, values = bundled
    vectors = json.loads((build.HERE / "vectors.json").read_text())

    lat = [vector["lat"] for vector in vectors]
    lon = [vector["lon"] for vector in vectors]
    readings = [vector["floor_ft"] for vector in vectors]
    expected = np.array(readings, dtype="f8")
    found = lakegrid.read_floor(header["grid"], values, lat, lon)
    assert found == pytest.approx(expected, abs=0.01, nan_ok=True)
    assert readings.count(None) >= 10
    assert len(readings) - readings.count(None) >= 40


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
