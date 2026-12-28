"""Checks of the icon generator. Only the last test needs data/raw/."""

import os
import shutil
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

import build

SURFACE = Path(
    os.environ.get(
        "PUEBLO_SURFACE",
        build.REPO
        / "data/raw/Pueblo Reservoir 2023 - Topobathymetric Data"
        / "Topobathymetric Surface"
        / "Topobathymetric_CO_2023_PuebloReservoir_SurfaceDEM_NGVD29.tif",
    )
)


def synthetic_floor():
    """A crooked lake with a thin arm, a separate pond, and dry ground."""
    floor_ft = np.full((240, 420), 4900.0)
    for col in range(20, 400):
        top = 20 + col // 3 + int(12 * np.sin(col / 25))
        floor_ft[top : top + 10 + col // 12, col] = 4875 - col / 4
    floor_ft[150:230, 300:306] = 4860
    floor_ft[10:20, 380:400] = 4800
    floor_ft[:5] = np.nan
    return floor_ft


def make_project(root):
    (root / build.ICONSET).mkdir(parents=True)
    shutil.copy(build.REPO / build.ICONSET / "Contents.json", root / build.ICONSET)
    return root


def written(root):
    return {
        path.relative_to(root): path.read_bytes()
        for path in sorted(root.rglob("*"))
        if path.is_file()
    }


def assert_inside_safe_circle(path):
    alpha = np.asarray(Image.open(path))[:, :, 3]
    size = alpha.shape[0]
    rows, cols = np.nonzero(alpha)
    assert rows.size > 0
    # The far corner of each pixel, so that no part of it is outside.
    x = np.abs(cols + 0.5 - size / 2) + 0.5
    y = np.abs(rows + 0.5 - size / 2) + 0.5
    assert np.hypot(x, y).max() <= size * build.SAFE_DP / build.LAYER_DP / 2


def check_icons(root):
    res = root / build.ANDROID_RES
    for density, factor in build.DENSITIES.items():
        folder = res / f"mipmap-{density}"
        assert Image.open(folder / "ic_launcher.png").size == (int(48 * factor),) * 2
        for name in ("foreground", "monochrome"):
            path = folder / f"ic_launcher_{name}.png"
            assert Image.open(path).size == (int(108 * factor),) * 2
            assert_inside_safe_circle(path)

    sizes = build.ios_sizes(root / build.ICONSET)
    assert sizes["Icon-App-1024x1024@1x.png"] == 1024
    assert sizes["Icon-App-83.5x83.5@2x.png"] == 167
    for name, size in sizes.items():
        image = Image.open(root / build.ICONSET / name)
        assert image.size == (size, size), name
        assert image.mode == "RGB", name
        assert "transparency" not in image.info, name


@pytest.fixture(scope="module")
def synthetic_project(tmp_path_factory):
    root = make_project(tmp_path_factory.mktemp("first"))
    build.write_icons(synthetic_floor(), root)
    return root


def test_largest_body_drops_ponds_and_joins_diagonals():
    water = np.array(
        [
            [1, 1, 0, 0, 0, 1],
            [0, 0, 1, 0, 0, 0],
            [0, 0, 0, 1, 1, 0],
            [1, 0, 0, 0, 0, 0],
        ],
        dtype=bool,
    )
    expected = water.copy()
    expected[0, 5] = expected[3, 0] = False
    assert np.array_equal(build.largest_body(water), expected)


def test_largest_body_joins_the_arms_of_a_u():
    water = np.array([[1, 0, 1], [1, 0, 1], [1, 1, 1]], dtype=bool)
    assert np.array_equal(build.largest_body(water), water)


def test_outputs_have_the_right_size_and_shape(synthetic_project):
    check_icons(synthetic_project)


def test_a_second_run_is_byte_identical(synthetic_project, tmp_path):
    root = make_project(tmp_path)
    build.write_icons(synthetic_floor(), root)
    assert written(root) == written(synthetic_project)


@pytest.mark.skipif(not SURFACE.exists(), reason="the survey is not in data/raw/")
def test_the_survey_draws_the_committed_icons(tmp_path):
    root = make_project(tmp_path)
    build.write_icons(build.read_survey(SURFACE), root)
    check_icons(root)
    # Pixels, not bytes, because another zlib compresses differently.
    for path in root.rglob("*.png"):
        committed = Image.open(build.REPO / path.relative_to(root))
        assert np.array_equal(np.asarray(Image.open(path)), np.asarray(committed)), path
