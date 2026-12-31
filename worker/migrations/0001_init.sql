-- Every time is in whole seconds since 1970, UTC.

-- What each gauge has said. Rows are only ever added: when a gauge changes its mind about a
-- time, that is a new row, and the newest row for a time is the one that counts.
CREATE TABLE readings (
	id INTEGER PRIMARY KEY,
	lake TEXT NOT NULL,
	source TEXT NOT NULL,
	station TEXT NOT NULL,
	read_at INTEGER NOT NULL,
	feet REAL NOT NULL,
	seen_at INTEGER NOT NULL,
	-- When the gauge last answered without it, so that it came between then and seen_at. Only for
	-- a reading newer than all before it, and null when the gauge had not answered before.
	missing_at INTEGER
);

CREATE INDEX readings_by_time ON readings (lake, source, station, read_at);

-- One row per source of a lake that has been asked.
CREATE TABLE sources (
	lake TEXT NOT NULL,
	source TEXT NOT NULL,
	station TEXT NOT NULL,
	answered_at INTEGER,
	-- When it last failed to answer. Null once it has answered since.
	failed_at INTEGER,
	PRIMARY KEY (lake, source, station)
);

-- One row per lake: the last attempt to refresh it, and the last level that passed the checks.
CREATE TABLE lakes (
	lake TEXT PRIMARY KEY,
	tried_at INTEGER NOT NULL,
	next_at INTEGER NOT NULL,
	-- Null while an attempt is under way.
	settled_at INTEGER,
	-- Why the last attempt gave no level. Null when it gave one.
	error TEXT,
	level_ft REAL,
	read_at INTEGER,
	source TEXT,
	station TEXT
);
