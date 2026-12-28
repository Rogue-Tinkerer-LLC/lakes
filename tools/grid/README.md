# Lake floor grid

This tool turns the Bureau of Reclamation's 2023 survey of Pueblo Reservoir into the two small files the app bundles in `assets/lakes/pueblo/`. You only need it to regenerate those files.

## Regenerate the files

You need Python 3.11 or later and the GDAL command line tools (`gdalwarp`). GDAL 3.10 is known to work.

```
python3 -m venv data/raw/work/venv
data/raw/work/venv/bin/pip install -r tools/grid/requirements.txt
data/raw/work/venv/bin/python tools/grid/build.py
```

The first run downloads about 250 MB into `data/raw/`, which git ignores. That folder grows to about 1 GB once unpacked. Every download is checked against a known SHA-256. Files that are already there are not downloaded again.

The tool writes `lake.json`, `floor.gz`, and `tools/grid/vectors.json`. A second run on the same machine writes identical bytes. Another zlib version may compress `floor.gz` differently, but the unpacked contents should match.

## Run the tests

```
cd tools/grid
../../data/raw/work/venv/bin/python -m pytest -rs
```

The tests in `test_lakegrid.py` need only the repository. The tests in `test_survey.py` compare the bundled grid with the raw survey, and are skipped when the survey is missing. They also need the storage table, which the tool does not download. Save `PuebloReservoir_PuebloDam_CO00299_2023_ACAP2_RISE.csv` from <https://data.usbr.gov/catalog/4596/item/133866> into `data/raw/`. Add `-s` to see the measured errors.

## What the tool does

1. It resamples the survey surface from 5 ft cells to cells of about 1.5 m on a WGS84 latitude and longitude grid. Each new cell takes the value of the nearest old cell. The new cells are slightly smaller than the old ones, so none is skipped and nothing is averaged.
2. It drops every cell with a floor above 4900 ft and trims the grid to what is left.
3. It stores each floor elevation as a 16-bit integer.

The survey uses the NAD27 datum, which is about 48 m from WGS84 here. `grid_to_wgs84.pipeline` holds the exact conversion, and `wgs84_to_grid.pipeline` is its inverse. Both need the correction grids that the tool downloads from `cdn.proj.org`. If a grid is missing, the conversion stops with an error.

## File format

The grid has `rows * cols` cells. Row 0 is the northernmost, and column 0 is the westernmost. Most cells have no data, so the file stores only the ones that do. A run is an unbroken stretch of cells with data in one row.

`floor.gz` is a gzip file of four tables, one after the other with nothing between them. All integers are unsigned and little-endian.

| Table | Type | Entries | Meaning |
| --- | --- | --- | --- |
| `row_runs` | 32-bit | `rows + 1` | Index of the first run of each row, then the total number of runs |
| `run_col` | 32-bit | number of runs | Column of the first cell of each run |
| `run_values` | 32-bit | number of runs + 1 | Index in `values` of the first cell of each run, then the total number of values |
| `values` | 16-bit | number of values | Floor of every cell with data |

Runs and values are ordered from north to south, and from west to east within a row. The runs of row `r` are `row_runs[r]` up to, but not including, `row_runs[r + 1]`. A row with no data has none. Run `i` covers `run_values[i + 1] - run_values[i]` cells, starting at column `run_col[i]`. Any cell outside every run has no data.

```
floor elevation in feet = base_ft + value * step_ft
```

For example, take a grid of 2 rows and 5 columns, with `-` for no data:

```
-  7  8  -  9
5  -  -  -  -
```

Its tables are `row_runs` = 0, 2, 3, `run_col` = 1, 4, 0, `run_values` = 0, 2, 3, 4, and `values` = 7, 8, 9, 5.

`lake.json` describes the grid:

| Key | Meaning |
| --- | --- |
| `format` | Version of this format, currently 2 |
| `id`, `name` | Short identifier and display name of the lake |
| `source` | Where the survey came from, and its license |
| `horizontal_datum` | Datum of every latitude and longitude |
| `vertical_datum` | Datum of every elevation |
| `grid.file` | Name of the grid file in the same folder |
| `grid.rows`, `grid.cols` | Size of the grid |
| `grid.north`, `grid.west` | Latitude and longitude of the center of the first cell |
| `grid.dlat`, `grid.dlon` | Cell size in degrees, both positive |
| `grid.base_ft`, `grid.step_ft` | How to turn a stored value into feet |
| `level_ft.min` | Lowest floor elevation, rounded down to 0.1 ft |
| `level_ft.max` | Design elevation of the spillway crest |
| `ellipsoid_to_datum_ft` | Converts a GPS height to the vertical datum, see below |
| `msl_to_datum_ft` | Feet to add to a mean sea level altitude reported by a phone |

The center of row `r` and column `c` is at latitude `north - r * dlat` and longitude `west + c * dlon`.

To convert a height above the WGS84 ellipsoid, in meters, to feet in the vertical datum:

```
height_m * 3937 / 1200 + c + per_deg_lon * (lon - lon0) + per_deg_lat * (lat - lat0)
```

## Reading the floor at a point

Take the value of the cell whose center is nearest. Do not interpolate.

```
row = floor((north - lat) / dlat + 0.5)
col = floor((lon - west) / dlon + 0.5)
```

If that cell is outside the grid or has no data, there is no reading.

`read_floor` in `lakegrid.py` is the reference version. `vectors.json` lists sample points with the answer it gives, so that a reader in another language can be checked against it. A `floor_ft` of `null` means no reading.
