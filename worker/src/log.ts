import { gaugeId, type Lake, type Source } from './lake';
import type { Reading } from './reading';

/** A reading, and when it was first seen with this value. */
export interface Logged extends Reading {
	seen: number;
	/** When the gauge last answered without it, if it is known to have been the next to come. */
	missing: number | null;
}

/**
 * Adds the readings the log does not have. One whose value differs from the logged one is added
 * after it, so the log keeps both, and the later one counts. Call it before noting the answer.
 */
export async function append(
	db: D1Database,
	lake: Lake,
	source: Source,
	readings: Reading[],
	now: number,
) {
	// The last one for a time is the one to keep, as it may be a correction.
	const byTime = new Map(readings.map((reading) => [reading.time, reading.feet]));
	// As one JSON value, since a statement takes at most 100 bound ones.
	await db
		.prepare(
			`INSERT INTO readings (lake, source, station, read_at, feet, seen_at, missing_at)
			SELECT ?1, ?2, ?3, new.value ->> 0, new.value ->> 1, ?4,
				CASE WHEN new.value ->> 0 > (
					SELECT max(read_at) FROM readings
					WHERE lake = ?1 AND source = ?2 AND station = ?3 AND read_at <= ?4
				) THEN (
					SELECT answered_at FROM sources
					WHERE lake = ?1 AND source = ?2 AND station = ?3
				) END
			FROM json_each(?5) AS new
			WHERE new.value ->> 1 IS NOT (
				SELECT feet FROM readings
				WHERE lake = ?1 AND source = ?2 AND station = ?3 AND read_at = new.value ->> 0
				ORDER BY id DESC LIMIT 1
			)`,
		)
		.bind(lake.id, source.kind, gaugeId(source), now, JSON.stringify([...byTime]))
		.run();
}

/** What the log holds from `since` to `now`, corrections after what they correct. */
export async function logged(
	db: D1Database,
	lake: Lake,
	source: Source,
	since: number,
	now: number,
): Promise<Logged[]> {
	const { results } = await db
		.prepare(
			`SELECT read_at AS time, feet, seen_at AS seen, missing_at AS missing FROM readings
			WHERE lake = ? AND source = ? AND station = ? AND read_at BETWEEN ? AND ?
			ORDER BY read_at, id`,
		)
		.bind(lake.id, source.kind, gaugeId(source), since, now)
		.all<Logged>();
	return results;
}

/**
 * The time of the newest reading the log holds from any of the lake's sources, but for those dated
 * later than they were seen.
 */
export function newest(db: D1Database, lake: Lake) {
	// Source by source, since the index finds each one's newest without going through the log.
	return db
		.prepare(
			`SELECT max((
				SELECT max(read_at) FROM readings
				WHERE lake = ?1 AND source = value ->> 'kind' AND station = value ->> 'id'
					AND read_at <= seen_at
			)) AS time FROM json_each(?2)`,
		)
		.bind(
			lake.id,
			JSON.stringify(lake.gauge.sources.map((one) => ({ kind: one.kind, id: gaugeId(one) }))),
		)
		.first<number>('time');
}
