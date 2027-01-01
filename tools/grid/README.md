# Lake floor grid

This tool turns a published survey of a lake into the two small files the app bundles in `assets/lakes/<lake>/`. You only need it to regenerate those files.

Each lake has a folder in `lakes/` with its settings, its coordinate conversions, and its sample points.

## Regenerate the files

You need Python 3.11 or later and the GDAL command line tools (`gdalinfo`, `gdal_translate`, `gdallocationinfo`, and `ogr2ogr`). GDAL 3.10 is known to work. Clear Creek's survey is a raster in an Esri geodatabase, which GDAL 3.7 or later reads by itself.

```
python3 -m venv data/raw/work/venv
data/raw/work/venv/bin/pip install -r tools/grid/requirements.txt
data/raw/work/venv/bin/python tools/grid/build.py pueblo
```

The argument is the name of a folder in `lakes/`.

The first run downloads the survey into `data/raw/`, which git ignores. Pueblo takes about 250 MB with its correction grids, and about 1 GB once unpacked. Every download is checked against a known SHA-256. Files that are already there are not downloaded again. The unpacked survey is compared with its archive on every run, and unpacked again if any file is missing or differs. So keep the archive.

| Lake | Survey download | Bytes | SHA-256 |
| --- | --- | --- | --- |
| `blue-mesa` | <https://www.usbr.gov/tsc/techreferences/reservoir/BlueMesaReservoir2019GISSurface.tif.zip> | 84,885,960 | `71feb56b490890bea0c84104acf4f8c0aa4c846bd206b7169d457dedf7970dc6` |
| `clear-creek` | <https://www.sciencebase.gov/catalog/file/get/58a375c9e4b0c825128801e8?name=Clear_Creek_Reservoir_Bathymetry_DEM.gdb.zip> | 88,362,039 | `27a6cfc1f07aae66aea8aca497b307f341215a10b7a706a7153b9e24b9bd7ec0` |
| `lake-isabel` | <https://www.usbr.gov/tsc/techreferences/reservoir/Lake%20Isabel%202012%20Reservoir%20Survey.zip> | 1,440,199 | `35e7e366e1b3f2e2421fc3774c06e01b1c66363adcf363f89801358a8f9a3ec4` |
| `navajo` | <https://www.usbr.gov/tsc/techreferences/reservoir/NavajoReservoir2019.adf.zip> | 280,597,724 | `d16e96e03063937243ab2b72adbedc47521bc2c3a1606e921ea97215b129be70` |
| `pinewood` | <https://www.usbr.gov/tsc/techreferences/reservoir/Pinewood%20Reservoir%20-%20Rattlesnake%20Dam%202012%20Bathymetric%20Survey.gdb.zip> | 2,203,552 | `cf90b3f5d1a6d5b85d3c38a00eb37dead9513dc4bcaafff82cb2d136c2253b01` |
| `pueblo` | <https://data.usbr.gov/rise/content-rise-public/rise/catalog-item/binary/Pueblo%20Reservoir%202023%20-%20Topobathymetric%20Data_0.zip> | 132,520,661 | `72343da95f8a63f99de1d1b3acf5a4c75726e798f76eae144fdcefad8ea3c9a2` |
| `shadow-mountain` | <https://data.usbr.gov/rise/content-rise-public/rise/catalog-item/binary/Shadow%20Mountain%20Lake%202019%20-%20Topobathymetric%20Data.zip> | 4,976,349 | `a7a4daf8c52dd6c88fde79ae3e590c6583a56123cfe2cab260124a760170c7a8` |

A lake with no `[gauge]` in its settings is not bundled yet. `build.py` stops on it, and the tests build its grid from the survey.

The tool writes `lake.json`, `floor.gz`, and the lake's `vectors.json`. A second run on the same machine writes identical bytes. Another zlib version may compress `floor.gz` differently, but the unpacked contents should match.

## Run the tests

```
cd tools/grid
../../data/raw/work/venv/bin/python -m pytest -rs
```

The tests in `test_lakegrid.py` and `test_soundings.py` need only the repository and the GDAL tools. The tests in `test_survey.py` compare the bundled grids with the raw surveys, and are skipped when a survey is missing. Pueblo's also need the storage table, which the tool does not download. Save `PuebloReservoir_PuebloDam_CO00299_2023_ACAP2_RISE.csv` from <https://data.usbr.gov/catalog/4596/item/133866> into `data/raw/`. Add `-s` to see the measured errors.

## What the tool does

1. It reads the survey surface as it is, in the survey's own cells. Nothing is resampled, moved, or averaged. Each floor is rounded up to 0.1 ft, so no cell is deeper than the survey. Where a lake sets `survey_cell_ft` smaller than its `cell_ft`, the survey's cells that fill one of the lake's are merged into it, with the highest floor in it. So no cell is deeper than any part of the survey it covers. Navajo goes from 5 ft cells to 10 ft, and Clear Creek from 1 ft to 5 ft. Where a survey's positions are in meters, the lake sets `survey_m_per_ft`, the meters in one foot, and the tool divides them by it. Floors are never converted, so a survey must have them in feet. Lake Isabel and Pinewood have no surface to read, so the tool makes one. See [A floor from soundings](#a-floor-from-soundings).
2. It drops every cell with a floor above the lake's `highest_floor_ft` and trims the grid to what is left.
3. It stores each floor elevation as a 16-bit integer, in steps of 0.1 ft.
4. It fits the formula that turns a WGS84 position into the survey's own coordinates.

`grid_to_wgs84.pipeline` holds the exact conversion from the survey's coordinates, and `wgs84_to_grid.pipeline` is its inverse.

| Lake | Cells | Cut above | Coordinates | Vertical datum |
| --- | --- | --- | --- | --- |
| `blue-mesa` | 10 ft | 7521 ft | NAD83(2011) Colorado Central State Plane (EPSG:6428) | RPVD, 4.71 ft lower than NAVD88 |
| `clear-creek` | 5 ft, merged from 1 ft | 8883 ft | NAD83(2011) UTM zone 13N (EPSG:6342), in international feet | NAVD88 |
| `lake-isabel` | 5 ft, from soundings | 8479 ft | NAD83(2011) Colorado South State Plane (EPSG:6432) | NAVD88 |
| `navajo` | 10 ft, merged from 5 ft | 6087 ft | NAD83(2011) New Mexico West State Plane (EPSG:6533) | RPVD, 2.97 ft lower than NAVD88 |
| `pinewood` | 5 ft, from soundings | 6581 ft | NAD83(2011) Colorado North State Plane (EPSG:6430) | RPVD, 5.54 ft lower than NAVD88 |
| `pueblo` | 5 ft | 4900 ft | NAD27 Colorado South State Plane (EPSG:26755) | NGVD29 |
| `shadow-mountain` | 5 ft | 8370 ft | NAD83(2011) Colorado North State Plane (EPSG:6430) | RPVD, 6.22 ft lower than NAVD88 |

RPVD is the Reclamation Project Vertical Datum, which the gauge at each dam reads in. The gauges at Clear Creek and Lake Isabel do not read in NAVD88, but heights over a zero of their own.

Shadow Mountain's survey says only NAD83. The tool takes it as NAD83(2011), since the survey's base station came from the National Geodetic Survey's online positioning service in 2019. The oldest NAD83 is 0.26 m from it at the lake, so that is the most this could be wrong by. The surveys of Clear Creek, Lake Isabel, and Pinewood are taken the same way, for the same reason.

Pueblo's coordinates are NAD27 Colorado South State Plane in US survey feet (EPSG:26755). NAD27 positions are about 48 m from WGS84 ones here. Its conversions need the correction grids that the tool downloads from `cdn.proj.org`. If a grid is missing, the conversion stops with an error.

### A floor from soundings

Lake Isabel and Pinewood were surveyed by boats that ran lines, and nothing was measured between two lines. A smooth surface through the soundings is a guess there, and it reads over 1 ft too deep at 10% to 17% of the soundings left out of it. So `soundings.py` errs shallow:

1. It joins the soundings and the shore into triangles (Delaunay).
2. Each cell takes the highest corner of every triangle it touches, even at an edge. So no cell is deeper than any sounding in it, or than the measurements around it.
3. The floor is moved to the gauge's datum by `to_datum_ft`, then rounded up to 0.1 ft.

These rules go with it:

- **The shore** is a closed contour that the survey drew, named by `shore_layer` and `shore_ft`. Only cells wholly inside it are kept, and only those wholly outside the islands in it. Its points are corners too, so the floor rises to the shore past the last sounding. They are higher than the soundings, so they never make a cell deeper. No other contour is used.
- **Triangles with an edge longer than `longest_edge_ft`** leave every cell they touch with no data.
- **Soundings at the same spot** count as the highest of them.

| | Lake Isabel | Pinewood |
| --- | --- | --- |
| Step along a line, median | 4 ft | 4 ft |
| Gap to the next line, median, 75%, and 90% | 23, 48, and 81 ft | 42, 80, and 118 ft |
| Shore, in the survey's NAVD88 | 8478 ft | 6582 ft |
| Longest edge | 125 ft | 150 ft |
| Inside the shore with no data | 0.2% | 4.2% |
| Left-out soundings read over 1 ft too deep | 0.5% | 0.2% |
| Floor above a smooth surface, on average | 2.9 ft | 3.4 ft |

Pinewood's empty cells are in three places at its southeast end. The largest, 2.5 acres, is the roped-off area at the outlet, where a spot is up to 204 ft from any sounding.

The last two rows are what the rule buys and what it costs. The soundings left out were stretches of 60 along the track, a fifth of them all. Smaller cells would give away only ~0.3 ft less, in four times as many cells.

### The fitted formula

A phone cannot run the exact conversion, so the tool fits a second-degree polynomial in latitude and longitude to `wgs84_to_grid.pipeline`, one for easting and one for northing. It is fitted on 3,600 points and checked on 491,401 others. It is valid over the grid and 200 m past its edges. Nothing beyond that has a reading anyway.

For Pueblo:

| Measured against the exact conversion | Result |
| --- | --- |
| Largest misfit | 0.155 ft, or 3% of a cell |
| 99.9th percentile | 0.143 ft |
| Cell centers that find their own cell | 100% |
| Random points in a cell that find their own cell | 99.11% |

The points that miss are within about 0.15 ft of a cell edge, and read the cell next door.

The largest misfit is 0.0002 ft at Shadow Mountain, 0.026 ft at Blue Mesa, and 0.083 ft at Navajo. Their conversions need no correction grids.

Pueblo's exact conversion jumps by about 0.24 ft at longitude -104.875 and by about 0.08 ft at latitude 38.325, because of how the correction grids are read there. A smooth formula has to split each jump, and a higher degree does not lower the largest misfit.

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
| `format` | Version of this format, currently 3 |
| `id`, `name` | Short identifier and display name of the lake |
| `source` | Where the survey came from, and its license |
| `horizontal_datum` | Datum of every latitude and longitude |
| `vertical_datum` | Datum of every elevation |
| `grid.file` | Name of the grid file in the same folder |
| `grid.rows`, `grid.cols` | Size of the grid |
| `grid.west_ft`, `grid.north_ft` | Easting of the west edge and northing of the north edge of the grid, in the survey's own coordinates |
| `grid.cell_ft` | Width and height of a cell |
| `grid.survey_cell_ft` | Width and height of the survey's own cells, where they were merged. Left out where they were not |
| `grid.longest_edge_ft` | The longest gap between soundings that the floor was made across, where the survey is soundings. Left out where it is a surface. See [A floor from soundings](#a-floor-from-soundings) |
| `grid.base_ft`, `grid.step_ft` | How to turn a stored value into feet |
| `grid.highest_floor_ft` | Ground above this elevation is left out |
| `grid.from_wgs84` | Converts a latitude and longitude to the survey's own coordinates, see below |
| `level_ft.min` | Lowest water level to accept: the lowest floor elevation, rounded down to 0.1 ft, unless the lake's `settings.toml` sets a higher one and says why |
| `level_ft.max` | Highest water level to accept. The lake's `settings.toml` says why |
| `level_max_age_hours` | How long a water level stays usable |
| `fast_fall_ft` | Only where the water falls so fast that a usable level can make depths read too deep. In `level_max_age_hours` after a reading, it falls by less than this 99 times in 100 |
| `gauge.sources` | Where to look the water level up, tried first to last |
| `gauge.sources[].kind` | `usgs` for the U.S. Geological Survey, `state` for Colorado's Division of Water Resources, or `usace` for the U.S. Army Corps of Engineers |
| `gauge.sources[].station` | The service's own ID for the gauge |
| `gauge.sources[].office` | The Army Corps of Engineers' office that keeps the readings. Only `usace` has it |
| `gauge.sources[].parameter` | What to ask for. Only `usgs` has it. The state's is always `ELEV` |
| `gauge.sources[].from_usgs` | The U.S. Geological Survey's gauge whose readings the state passes on. Left out when the gauge is not theirs |
| `gauge.sources[].zero_ft` | The elevation of the gauge's zero in the vertical datum, which the server adds to every reading. Left out when the gauge reads elevations |
| `gauge.min_readings` | The fewest readings in the last 3 days to trust, about two days' worth |
| `gauge.max_jump_ft` | The most that the median of the newest 8 readings may differ from the median of the last 3 days |
| `ellipsoid_to_datum_ft` | Pueblo only. Converts a GPS height to the vertical datum, see below |
| `msl_to_datum_ft` | Pueblo only. Feet to add to a mean sea level altitude reported by a phone |
| `magnetic_declination_deg` | Degrees that magnetic north is east of true north at the lake |
| `magnetic_declination_date` | The day that declination is for |

To convert a height above the WGS84 ellipsoid, in meters, to feet in the vertical datum:

```
height_m * 3937 / 1200 + c + per_deg_lon * (lon - lon0) + per_deg_lat * (lat - lat0)
```

## Reading the floor at a point

Convert the point to the survey's own coordinates with the numbers in `grid.from_wgs84`. Both `easting_ft` and `northing_ft` are lists of six coefficients, used the same way:

```
x = lon - lon0
y = lat - lat0
c[0] + c[1] * x + c[2] * y + c[3] * x * x + c[4] * x * y + c[5] * y * y
```

Then take the value of the cell the point is in. Do not interpolate.

```
row = floor((north_ft - northing) / cell_ft)
col = floor((easting - west_ft) / cell_ft)
```

If that cell is outside the grid or has no data, there is no reading.

`read_floor` in `lakegrid.py` is the reference version. Each lake's `vectors.json` lists sample points with the coordinates and the floor it gives, so that a reader in another language can be checked against it. A `floor_ft` of `null` means no reading.
