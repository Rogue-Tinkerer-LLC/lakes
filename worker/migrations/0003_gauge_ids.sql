-- A station alone does not tell a gauge from the others: the Corps of Engineers has offices, and
-- the USGS has parameters. From here on, `station` holds them too, as `gaugeId` in src/lake.ts
-- writes them. These are the only two gauges logged so far that have one.
UPDATE readings SET station = 'SPA/Navajo.Elev.Inst.1Hour.0.DCP-rev'
WHERE source = 'usace' AND station = 'Navajo.Elev.Inst.1Hour.0.DCP-rev';
UPDATE readings SET station = 'USGS-07099350/62614'
WHERE source = 'usgs' AND station = 'USGS-07099350';

-- The new version can have asked already, and written its own row.
UPDATE OR REPLACE sources SET station = 'SPA/Navajo.Elev.Inst.1Hour.0.DCP-rev'
WHERE source = 'usace' AND station = 'Navajo.Elev.Inst.1Hour.0.DCP-rev';
UPDATE OR REPLACE sources SET station = 'USGS-07099350/62614'
WHERE source = 'usgs' AND station = 'USGS-07099350';

UPDATE lakes SET station = 'SPA/Navajo.Elev.Inst.1Hour.0.DCP-rev'
WHERE source = 'usace' AND station = 'Navajo.Elev.Inst.1Hour.0.DCP-rev';
UPDATE lakes SET station = 'USGS-07099350/62614'
WHERE source = 'usgs' AND station = 'USGS-07099350';
