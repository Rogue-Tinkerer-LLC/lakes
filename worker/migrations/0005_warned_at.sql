-- When the warning about the gauge was sent. Null when none was since it last gave a level.
ALTER TABLE sources ADD COLUMN warned_at INTEGER;
