"""A lake floor grid from a survey published as points, not as a surface.

Nothing was measured between two lines of soundings, so no cell may be deeper than the
measurements around it. The points are joined into triangles, and each cell takes the
highest corner of every triangle it touches.
"""

import json
import math
import subprocess

import numpy as np
from scipy.spatial import Delaunay

# Square feet, far under any real triangle. Keeps a cell that only just touches one.
TOUCH_SQ_FT = 1e-6


def read_geometries(path, layer):
    """The coordinates of every feature in a layer, in its own units."""
    output = subprocess.check_output(
        ["ogr2ogr", "-f", "GeoJSON", "-lco", "RFC7946=NO", "-dim", "XYZ"]
        + ["/vsistdout/", str(path), layer]
    )
    return [feature["geometry"] for feature in json.loads(output)["features"]]


def read_points(path, layers):
    """Easting, northing, and floor of every sounding in the layers."""
    return np.array(
        [
            geometry["coordinates"]
            for layer in layers
            for geometry in read_geometries(path, layer)
        ]
    )


def read_rings(path, layer, level_ft):
    """The closed contours at a level, the one with the most area first."""
    rings = []
    for geometry in read_geometries(path, layer):
        for line in geometry["coordinates"]:
            line = np.array(line)
            closed = np.array_equal(line[0, :2], line[-1, :2])
            if closed and np.all(line[:, 2] == level_ft):
                rings.append(line)
    if not rings:
        raise SystemExit(f"{layer} has no closed contour at {level_ft} ft")
    return sorted(rings, key=ring_area, reverse=True)


def ring_area(ring):
    x, y = (ring[:, :2] - ring[0, :2]).T
    return abs(np.sum(x[:-1] * y[1:] - x[1:] * y[:-1])) / 2


def touched_cells(corners, shape):
    """Which cells a triangle touches, its edges included.

    The corners are in cells east and south of the grid's northwest corner. Two equal
    corners make it a line. Returns the slices of the block of cells around the
    triangle, and a mask of that block.
    """
    low = np.ceil(corners.min(axis=0)).astype(int) - 1
    high = np.floor(corners.max(axis=0)).astype(int) + 1
    left, top = np.maximum(low, 0)
    right, bottom = np.maximum(np.minimum(high, shape[::-1]), 0)
    x = np.arange(left, right) + 0.5
    y = np.arange(top, bottom)[:, None] + 0.5
    (ax, ay), (bx, by), (cx, cy) = corners
    turn = math.copysign(1, (bx - ax) * (cy - ay) - (by - ay) * (cx - ax))
    touched = np.ones((len(y), len(x)), dtype=bool)
    for (x0, y0), (x1, y1) in ((corners[i], corners[(i + 1) % 3]) for i in range(3)):
        dx, dy = (x1 - x0) * turn, (y1 - y0) * turn
        # How far the cell's best corner is on the triangle's side of this edge.
        reach = (abs(dx) + abs(dy)) / 2
        touched &= dx * (y - y0) - dy * (x - x0) + reach >= -TOUCH_SQ_FT
    return (slice(top, bottom), slice(left, right)), touched


def highest_corners(cells_xy, floor_ft, shape, longest_edge):
    """The highest corner of every triangle each cell touches, NaN for no data.

    Positions and the longest edge are in cells. A cell that touches a triangle with a
    longer edge has no data, and neither has one that touches no triangle.
    """
    triangles = Delaunay(cells_xy)
    floor_ft = floor_ft.copy()
    # The triangles leave out a point at the same spot as another. The highest wins.
    left_out, _, kept = triangles.coplanar.T
    np.maximum.at(floor_ft, kept, floor_ft[left_out])

    highest = np.full(shape, -np.inf)
    for simplex in triangles.simplices:
        corners = cells_xy[simplex]
        edges = np.hypot(*(corners - np.roll(corners, 1, axis=0)).T)
        # Above any real floor, so that no other triangle can fill the cell.
        floor = np.inf if edges.max() > longest_edge else floor_ft[simplex].max()
        block, touched = touched_cells(corners, shape)
        np.maximum(highest[block], floor, out=highest[block], where=touched)
    return np.where(np.isinf(highest), np.nan, highest)


def inside_shore(rings, shape):
    """Cells wholly inside the first ring, and wholly outside the others.

    The rings are in cells.
    """
    crossed = np.zeros(shape, dtype=bool)
    inside = np.zeros((len(rings), *shape), dtype=bool)
    x = np.arange(shape[1]) + 0.5
    y = np.arange(shape[0]) + 0.5
    for ring, found in zip(rings, inside, strict=True):
        for (x0, y0), (x1, y1) in zip(ring[:-1], ring[1:], strict=True):
            line = np.array([(x0, y0), (x1, y1), (x1, y1)])
            block, touched = touched_cells(line, shape)
            crossed[block] |= touched
            # A center is inside when the ring passes an odd number of times east of it.
            rows = np.flatnonzero((y0 <= y) != (y1 <= y))
            at = x0 + (y[rows] - y0) * (x1 - x0) / (y1 - y0 or 1)
            found[rows] ^= x < at[:, None]
    return inside[0] & ~inside[1:].any(axis=0) & ~crossed


def round_up(floor_ft, step_ft):
    """Up to a whole step, but not for a residue such as 6578.4000000001."""
    steps_per_ft = round(1 / step_ft)
    return np.ceil(np.round(floor_ft * steps_per_ft, 6)) / steps_per_ft


def make_floor(points, rings, cell_ft, longest_edge_ft):
    """The floor in feet, NaN for no data, and the grid's west and north edges.

    The rings are the shore, the lake's own first and its islands after. They are
    measurements too: with them, the floor rises to the shore past the last sounding.
    """
    west_ft, south_ft = np.floor(rings[0][:, :2].min(axis=0) / cell_ft) * cell_ft
    east_ft, north_ft = np.ceil(rings[0][:, :2].max(axis=0) / cell_ft) * cell_ft
    shape = (
        round((north_ft - south_ft) / cell_ft),
        round((east_ft - west_ft) / cell_ft),
    )

    def to_cells(xyz):
        return np.column_stack([xyz[:, 0] - west_ft, north_ft - xyz[:, 1]]) / cell_ft

    everything = np.concatenate([points, *rings])
    floor_ft = highest_corners(
        to_cells(everything), everything[:, 2], shape, longest_edge_ft / cell_ft
    )
    floor_ft[~inside_shore([to_cells(ring) for ring in rings], shape)] = np.nan
    return floor_ft, float(west_ft), float(north_ft)


def read_survey(path, points):
    """The soundings and the shore that a lake's [points] settings name."""
    return (
        read_points(path, points["layers"]),
        read_rings(path, points["shore_layer"], points["shore_ft"]),
    )
