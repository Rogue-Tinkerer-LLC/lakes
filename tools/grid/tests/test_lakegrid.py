"""Checks that need nothing but the repository."""

import gzip
import hashlib
import json

import numpy as np
import pytest

import build
import lakegrid

GRID = {
    "north": 10.0,
    "west": 20.0,
    "dlat": 1.0,
    "dlon": 1.0,
    "base_ft": 100.0,
    "step_ft": 0.1,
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


def test_reads_the_nearest_cell():
    assert read(9.6, 20.4) == pytest.approx(100.0)
    assert read(9.6, 20.6) == pytest.approx(110.0)
    assert read(9.4, 20.4) == pytest.approx(130.0)
    assert read(9.4, 21.4) == pytest.approx(140.0)


def test_nearest_cell_without_data_gives_no_reading():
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

    header, values = build.make_asset(floor_ft, 38.3, -104.9)

    grid = header["grid"]
    assert (grid["rows"], grid["cols"]) == values.shape == (2, 4)
    assert grid["north"] == pytest.approx(38.3 - 2 * 0.0000135)
    assert grid["west"] == pytest.approx(-104.9 + 0.0000171)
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
    ]
    assert header["format"] == 2
    assert header["id"] == "pueblo"
    grid = header["grid"]
    assert (grid["dlat"], grid["dlon"]) == (0.0000135, 0.0000171)
    assert (grid["base_ft"], grid["step_ft"]) == (4700.0, 0.1)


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

    assert vectors == build.make_vectors(header["grid"], values)
    readings = [vector["floor_ft"] for vector in vectors]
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
