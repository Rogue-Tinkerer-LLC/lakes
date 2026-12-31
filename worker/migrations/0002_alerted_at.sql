-- When the last notice that the lake had no data for 24 hours was sent. Null when none ever was.
ALTER TABLE lakes ADD COLUMN alerted_at INTEGER;
