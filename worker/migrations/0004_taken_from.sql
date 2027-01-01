-- The readings the level was taken from, as JSON, to tell when the gauge withdraws them. Null for a
-- level from before this was kept, and with no level.
ALTER TABLE lakes ADD COLUMN taken_from TEXT;
