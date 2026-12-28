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

The tool writes `lake.json`, `floor.u16.gz`, and `tools/grid/vectors.json`. A second run on the same machine writes identical bytes. Another zlib version may compress `floor.u16.gz` differently, but the unpacked contents should match.

## Run the tests

```
cd tools/grid
../../data/raw/work/venv/bin/python -m pytest -rs
```

The tests in `test_lakegrid.py` need only the repository. The tests in `test_survey.py` compare the bundled grid with the raw survey, and are skipped when the survey is missing. They also need the storage table, which the tool does not download. Save `PuebloReservoir_PuebloDam_CO00299_2023_ACAP2_RISE.csv` from <https://data.usbr.gov/catalog/4596/item/133866> into `data/raw/`. Add `-s` to see the measured errors.

## What the tool does

1. It resamples the survey surface from 5 ft cells to cells of about 5 m on a WGS84 latitude and longitude grid. Each new cell is the average of the old cells it covers.
2. It drops every cell with a floor above 4900 ft and trims the grid to what is left.
3. It stores each floor elevation as a 16-bit integer.

The survey uses the NAD27 datum, which is about 48 m from WGS84 here. `grid_to_wgs84.pipeline` holds the exact conversion, and `wgs84_to_grid.pipeline` is its inverse. Both need the correction grids that the tool downloads from `cdn.proj.org`. If a grid is missing, the conversion stops with an error.

## File format

`floor.u16.gz` is a gzip file of `rows * cols` unsigned 16-bit little-endian integers. They are stored row by row. The first row is the northernmost, and the first column is the westernmost.

```
floor elevation in feet = base_ft + value * step_ft
```

The value 65535 means no data.

`lake.json` describes the grid:

| Key | Meaning |
| --- | --- |
| `format` | Version of this format, currently 1 |
| `id`, `name` | Short identifier and display name of the lake |
| `source` | Where the survey came from, and its license |
| `horizontal_datum` | Datum of every latitude and longitude |
| `vertical_datum` | Datum of every elevation |
| `grid.file` | Name of the grid file in the same folder |
| `grid.rows`, `grid.cols` | Size of the grid |
| `grid.north`, `grid.west` | Latitude and longitude of the center of the first cell |
| `grid.dlat`, `grid.dlon` | Cell size in degrees, both positive |
| `grid.base_ft`, `grid.step_ft`, `grid.nodata` | How to decode the integers |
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

1. Find the four cell centers around the point. If all four have data, interpolate between them (bilinear).
2. Otherwise, use the nearest cell center if it has data.
3. Otherwise, there is no reading. This includes any point more than half a cell outside the grid.

`read_floor` in `lakegrid.py` is the reference version. `vectors.json` lists sample points with the answer it gives, so that a reader in another language can be checked against it. A `floor_ft` of `null` means no reading.
