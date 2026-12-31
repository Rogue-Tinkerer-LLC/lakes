import type { Lake, Source } from './lake';
import { chooseLevel, history } from './level';
import { append, logged } from './log';
import type { Reading } from './reading';
import { defaultInterval, nextAttempt } from './schedule';
import { ask, type Keys } from './upstream';

export interface Env extends Keys {
	DB: D1Database;
}

const hour = 3600;

/** How long to wait before asking again about an attempt that is still under way. */
const minute = 60;

/** For all of a lake's sources together, since the app gives up after 10 seconds. */
const upstreamBudgetMs = 7000;

/** Asking back this far past the last reading picks up late ones and corrections. */
const overlap = 24 * hour;

type Trouble =
	/** No source gave any reading. */
	| 'UPSTREAM_UNAVAILABLE'
	/** A source answered, and its readings failed the checks. */
	| 'READINGS_NOT_TRUSTED';

/** What the answer says of one lake. */
export interface LakeLevel {
	level_ft?: number;
	read_at?: string;
	source?: string;
	/** The level is too old to use after this. */
	use_until?: string;
	refresh_after?: string;
	error?: string;
	try_again_after?: string;
}

interface Row {
	lake: string;
	tried_at: number;
	next_at: number;
	settled_at: number | null;
	error: string | null;
	level_ft: number | null;
	read_at: number;
	source: string;
	station: string;
}

/** Tries each lake that is due, then gives the level of every lake. */
export async function levels(env: Env, lakes: Lake[]) {
	const due = await claim(env.DB, lakes, unixNow());
	await Promise.all(due.map((lake) => refresh(env, lake, unixNow())));

	const { results } = await env.DB.prepare('SELECT * FROM lakes').all<Row>();
	const now = unixNow();
	const answers = lakes.map((lake) => {
		// Every lake has a row once it has been claimed.
		const row = results.find((row) => row.lake === lake.id)!;
		return { id: lake.id, ...describe(lake, row, now) };
	});
	return {
		body: {
			now: iso(now),
			lakes: Object.fromEntries(answers.map(({ id, level }) => [id, level])),
		},
		maxAge: Math.max(minute, Math.min(...answers.map(({ next }) => next)) - now),
	};
}

/**
 * The lakes whose next attempt is due, now marked as tried. One statement, so that of many
 * requests at once only one gets each lake.
 */
async function claim(db: D1Database, lakes: Lake[], now: number) {
	const { results } = await db
		.prepare(
			`INSERT INTO lakes (lake, tried_at, next_at)
			SELECT value, ?1, ?1 + ${defaultInterval} FROM json_each(?2) WHERE true
			ON CONFLICT (lake) DO UPDATE
			SET tried_at = excluded.tried_at, next_at = excluded.next_at, settled_at = NULL
			WHERE next_at <= excluded.tried_at
			RETURNING lake`,
		)
		.bind(now, JSON.stringify(lakes.map(({ id }) => id)))
		.all<{ lake: string }>();
	return lakes.filter(({ id }) => results.some(({ lake }) => lake === id));
}

/** Asks the lake's sources in turn, until the log of one gives a level. */
async function refresh(env: Env, lake: Lake, now: number) {
	const { sources } = lake.gauge;
	let error: Trouble = 'UPSTREAM_UNAVAILABLE';
	for (const source of sources) {
		const before = await logged(env.DB, lake, source, now - history, now);
		const readings = await ask(
			source,
			firstMissing(before, lake, now),
			env,
			upstreamBudgetMs / sources.length,
		);
		if (readings.length === 0) continue;
		await append(env.DB, lake, source, readings, now);
		const log = await logged(env.DB, lake, source, now - history, now);
		const level = chooseLevel(log, lake, now);
		if (level) return accept(env.DB, lake, source, level, now, nextAttempt(log, now));
		error = 'READINGS_NOT_TRUSTED';
	}
	await env.DB.prepare('UPDATE lakes SET settled_at = ?, next_at = ?, error = ? WHERE lake = ?')
		.bind(now, now + defaultInterval, error, lake.id)
		.run();
}

function firstMissing(log: Reading[], lake: Lake, now: number) {
	// With too few to judge by, the gauge may have more than it gave before.
	if (log.length < lake.gauge.min_readings) return now - history;
	return Math.max(now - history, log[log.length - 1].time - overlap);
}

async function accept(
	db: D1Database,
	lake: Lake,
	source: Source,
	level: Reading,
	now: number,
	next: number,
) {
	await db
		.prepare(
			`UPDATE lakes SET settled_at = ?, next_at = ?, error = NULL,
				level_ft = ?, read_at = ?, source = ?, station = ?
			WHERE lake = ?`,
		)
		.bind(now, next, level.feet, level.time, source.kind, source.station, lake.id)
		.run();
}

function describe(lake: Lake, row: Row, now: number): { level: LakeLevel; next: number } {
	const underWay = row.settled_at === null && now < row.tried_at + minute;
	const next = underWay ? row.tried_at + minute : row.next_at;
	const useUntil = row.read_at + lake.level_max_age_hours * hour;
	const trusted =
		row.level_ft !== null &&
		now <= useUntil &&
		// A source taken out of the lake file is no longer ours to pass on.
		lake.gauge.sources.some(({ kind, station }) => kind === row.source && station === row.station);
	const error = row.error ?? (trusted ? null : 'UPSTREAM_UNAVAILABLE');
	return {
		next,
		level: {
			...(trusted && {
				level_ft: row.level_ft!,
				read_at: iso(row.read_at),
				source: row.source,
				use_until: iso(useUntil),
			}),
			...(error ? { error, try_again_after: iso(next) } : { refresh_after: iso(next) }),
		},
	};
}

const unixNow = () => Math.floor(Date.now() / 1000);

const iso = (time: number) => new Date(time * 1000).toISOString().replace('.000Z', 'Z');
