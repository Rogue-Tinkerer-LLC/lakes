"""Checks of a floor made from soundings, on made-up ones with a known answer."""

import json
import shutil
import subprocess

import numpy as np
import pytest

import build
import soundings

NONE = np.nan


def highest(corners, shape, longest_edge=100.0):
    """The grid from a list of (column, row, floor), in cells from the northwest."""
    corners = np.array(corners, dtype="f8")
    return soundings.highest_corners(corners[:, :2], corners[:, 2], shape, longest_edge)


def square_ring(low, high, floor_ft, step=1.0):
    """A closed shore around a square, with a point every step."""
    along = np.arange(low, high, step)
    first, last = np.full(len(along), low), np.full(len(along), high)
    back = high + low - along
    x = np.concatenate([along, last, back, first, [low]])
    y = np.concatenate([first, along, last, back, [low]])
    return np.column_stack([x, y, np.full(len(x), floor_ft)])


def test_every_cell_a_triangle_touches_takes_its_highest_corner():
    # The long side runs from (2.5, 0.5) to (0.5, 2.5), so it only just touches the
    # corners of two cells at (2, 1) and (1, 2). Nothing is measured past it.
    found = highest([(0.5, 0.5, 10), (2.5, 0.5, 12), (0.5, 2.5, 11)], (4, 4))

    expected = [
        [12, 12, 12, NONE],
        [12, 12, 12, NONE],
        [12, 12, NONE, NONE],
        [NONE, NONE, NONE, NONE],
    ]
    assert np.array_equal(found, expected, equal_nan=True)


def test_cell_on_two_triangles_takes_the_higher():
    # Split from (0.5, 3.5) to (3.5, 0.5), since the fourth corner is outside the
    # circle through the other three.
    corners = [(0.5, 0.5, 10), (3.5, 0.5, 11), (0.5, 3.5, 12), (4.5, 4.5, 20)]

    found = highest(corners, (5, 5))

    # Their centers are in the lower triangle, or on the edge that the two share.
    assert found[1, 2] == found[2, 1] == 20
    assert found[0, 0] == found[0, 1] == found[1, 0] == 12
    assert found[3, 3] == found[4, 4] == 20


def test_no_cell_is_deeper_than_any_corner_around_any_spot_in_it():
    rng = np.random.default_rng(2012)
    points = np.column_stack([rng.uniform(0, 30, (80, 2)), rng.uniform(0, 50, 80)])

    found = highest(points, (30, 30))

    triangles = soundings.Delaunay(points[:, :2])
    spots = rng.uniform(0, 30, (100_000, 2))
    triangle = triangles.find_simplex(spots)
    spots, triangle = spots[triangle >= 0], triangle[triangle >= 0]
    corners_ft = points[triangles.simplices[triangle], 2]
    col, row = spots.astype(int).T
    assert np.all(found[row, col] >= corners_ft.max(axis=1))
    col, row = points[:, :2].astype(int).T
    assert np.all(found[row, col] >= points[:, 2])


def test_cells_under_a_long_edge_have_no_data():
    corners = [(0.5, 0.5, 10), (0.5, 2.5, 10), (2.5, 1.5, 10), (12.5, 1.5, 10)]

    found = highest(corners, (3, 13), longest_edge=5.0)

    # The two long triangles also touch the cells they share with the short one.
    assert found[1, 0] == 10
    assert np.isnan(found[1, 2:]).all()
    assert highest(corners, (3, 13))[1].tolist() == [10] * 13


@pytest.mark.parametrize("floors_ft", [(10, 15), (15, 10)])
def test_highest_sounding_at_one_spot_wins(floors_ft):
    first, second = floors_ft
    corners = [(0.5, 0.5, first), (2.5, 0.5, 11), (0.5, 2.5, 11), (0.5, 0.5, second)]

    assert np.nanmin(highest(corners, (3, 3))) == 15


def test_floors_are_rounded_up_to_the_step():
    floor_ft = np.array([8405.0, 8405.01, 8405.1, 8405.1000000001, 8405.19, NONE])

    found = soundings.round_up(floor_ft, 0.1)

    expected = [8405.0, 8405.1, 8405.1, 8405.1, 8405.2, NONE]
    assert found == pytest.approx(np.array(expected), abs=1e-9, nan_ok=True)


def test_shore_bounds_the_lake_and_its_islands():
    points = np.array([(20, 20, 50), (20, 80, 50), (80, 20, 50), (80, 80, 50)], "f8")
    shore, island = square_ring(2.5, 97.5, 90.0), square_ring(42.5, 57.5, 90.0)

    floor_ft, west_ft, north_ft = soundings.make_floor(
        points, [shore, island], 5.0, 200.0
    )

    assert (west_ft, north_ft) == (0.0, 100.0)
    has_data = ~np.isnan(floor_ft)
    expected = np.zeros((20, 20), dtype=bool)
    expected[1:19, 1:19] = True  # the shore crosses the cells at the edge
    expected[8:12, 8:12] = False
    assert np.array_equal(has_data, expected)
    # Past the last sounding, the floor is at the shore and not at the sounding.
    assert floor_ft[1, 10] == 90.0


def test_grid_is_the_right_way_up():
    points = np.array([(x, y, 7) for x in (5, 10, 15) for y in (5, 10, 15)])
    # Only the sounding in the northwest is higher than the shore.
    points[2, 2] = 30
    move = (1000, 2000, 0)

    floor_ft, west_ft, north_ft = soundings.make_floor(
        points + move, [square_ring(0, 20, 9.0) + move], 2.0, 100.0
    )

    assert (west_ft, north_ft) == (1000.0, 2020.0)
    assert floor_ft[2, 2] == 30.0
    assert floor_ft[2, 7] == floor_ft[7, 2] == floor_ft[7, 7] == 9.0


def test_shore_never_makes_a_cell_deeper():
    rng = np.random.default_rng(2012)
    points = np.column_stack([rng.uniform(10, 90, (200, 2)), rng.uniform(0, 50, 200)])
    ring = square_ring(0, 100, 60.0)

    with_shore, _, _ = soundings.make_floor(points, [ring], 2.0, 1000.0)
    without = soundings.highest_corners(
        np.column_stack([points[:, 0], 100 - points[:, 1]]) / 2,
        points[:, 2],
        with_shore.shape,
        1000.0,
    )

    both = ~np.isnan(with_shore) & ~np.isnan(without)
    assert both.sum() > 1000
    assert np.all(with_shore[both] >= without[both])


def test_soundings_are_moved_to_the_datum_and_rounded_up():
    lake = {"cell_ft": 5.0, "points": {"longest_edge_ft": 200.0, "to_datum_ft": -5.5}}
    points = np.array([(x, y, 50.12) for x in (20, 50, 80) for y in (20, 50, 80)], "f8")

    floor_ft, _, _ = build.grid_soundings(lake, points, [square_ring(0, 100, 90.0)])

    assert np.nanmin(floor_ft) == pytest.approx(44.7)  # 44.62
    assert np.nanmax(floor_ft) == pytest.approx(84.5)


def test_only_a_ring_that_closes_exactly_is_a_shore(monkeypatch):
    ring, almost = square_ring(0, 20, 8478.0), square_ring(0, 30, 8478.0)
    almost[-1, 1] += 0.005
    lines = [almost.tolist(), ring.tolist()]
    monkeypatch.setattr(
        soundings, "read_geometries", lambda path, layer: [{"coordinates": lines}]
    )

    rings = soundings.read_rings("survey.gdb", "Contours", 8478.0)
    assert [found.tolist() for found in rings] == [ring.tolist()]

    lines.pop()
    with pytest.raises(SystemExit, match="Contours has no closed contour at 8478.0 ft"):
        soundings.read_rings("survey.gdb", "Contours", 8478.0)


@pytest.mark.skipif(not shutil.which("ogr2ogr"), reason="GDAL is not installed")
def test_soundings_and_closed_contours_are_read(tmp_path):
    def write(layer, kind, shapes):
        features = [
            {
                "type": "Feature",
                "properties": {},
                "geometry": {"type": kind, "coordinates": shape},
            }
            for shape in shapes
        ]
        file = tmp_path / f"{layer}.geojson"
        file.write_text(json.dumps({"type": "FeatureCollection", "features": features}))
        subprocess.run(
            ["ogr2ogr", "-q", "-f", "GPKG", "-update", "-append", "-nln", layer]
            + ["-a_srs", "EPSG:2232", str(tmp_path / "survey.gpkg"), str(file)],
            check=True,
        )

    small, large = (square_ring(0, size, 8478.0, 5.0).tolist() for size in (10, 20))
    lower = square_ring(0, 20, 8477.0, 5.0).tolist()
    subprocess.run(
        ["ogr2ogr", "-q", "-f", "GPKG", str(tmp_path / "survey.gpkg")] + ["/vsistdin/"],
        input='{"type": "FeatureCollection", "features": []}',
        text=True,
        check=True,
    )
    write("boat", "Point", [(3128000.25, 1479000.5, 8405.1)])
    write("walked", "Point", [(3128001.0, 1479001.0, 8476.2)])
    write("contours", "MultiLineString", [[small], [large[:-1]], [lower], [large]])

    points, rings = soundings.read_survey(
        tmp_path / "survey.gpkg",
        {"layers": ["boat", "walked"], "shore_layer": "contours", "shore_ft": 8478.0},
    )

    assert points.tolist() == [
        [3128000.25, 1479000.5, 8405.1],
        [3128001.0, 1479001.0, 8476.2],
    ]
    assert [ring.tolist() for ring in rings] == [large, small]
