import { gaugeId, type Lake, type Source } from './lake';
import { chooseLevel, hasFallen, history, isOutside, type Level, stands } from './level';
import { append, logged, newest } from './log';
import { type Notice, notify, type NotifySettings } from './notify';
import { defaultInterval, minInterval, nextAttempt } from './schedule';
import { ask, type Keys } from './upstream';

export interface Env extends Keys, NotifySettings {
	DB: D1Database;
}

const hour = 3600;
const day = 24 * hour;

/** How long to wait before asking again about an attempt that is still under way. */
const minute = 60;

/** For all of a lake's sources together. */
const upstreamBudgetMs = 7000;

/** For all that a caller waits for, the database too, since the app gives up after 20 seconds. */
const answerBudgetMs = 8000;

type Trouble =
	/** No source gave any reading. */
	| 'UPSTREAM_UNAVAILABLE'
	/** A source answered, and its readings failed the checks. */
	| 'READINGS_NOT_TRUSTED'
	/** The trouble is ours. */
	| 'INTERNAL_ERROR';

/** What the answer says of one lake. With no level and no error, there is nothing yet. */
export interface LakeLevel {
	water?: { level: number; unit: string };
	read_at?: string;
	source?: string;
	/** The level is too old to use after this. */
	use_until?: string;
	refresh_after?: string;
	error?: string;
	try_again_after?: string;
}

/** Which source a row is about. */
interface Origin {
	source: string;
	/** Its `gaugeId`. */
	station: string;
}

interface Row extends Origin {
	lake: string;
	tried_at: number;
	next_at: number;
	settled_at: number | null;
	error: string | null;
	level_ft: number | null;
	read_at: number;
	/** The readings of the level, as JSON. */
	taken_from: string | null;
	alerted_at: number | null;
}

/**
 * Tries each lake that is due, then gives the level of every lake, or what is known of it when the
 * attempts take too long. Those go on, and `attempts` ends with them and the notices about them.
 * Neither ever rejects: trouble is told per lake. `maxAge` is null when the answer is not to be kept.
 */
export async function levels(env: Env, lakes: Lake[]) {
	const start = unixNow();
	const failed = new Set<string>();
	const warnings: Notice[] = [];
	/** The lakes whose attempt asked a source and logged what it gave. */
	const checked: { lake: Lake; row: Row }[] = [];
	let rows: Row[] = [];
	let hasRead = false;
	const read = async () => {
		try {
			rows = await readRows(env.DB);
			hasRead = true;
		} catch {
			// What is known so far has to do.
		}
	};
	const attempts = (async () => {
		// Read at once too, to have the last levels if time runs out.
		const [due] = await Promise.all([claim(env.DB, lakes, start).catch(() => []), read()]);
		// The read can have come before the claim.
		rows = [...due.map(({ row }) => row), ...rows];
		await Promise.all(
			due.map(({ lake, row }) =>
				refresh(env, lake, row, warnings)
					.then((asked) => {
						if (asked) checked.push({ lake, row });
					})
					.catch(async () => {
						failed.add(lake.id);
						// So that later callers are told too, if the database still takes this much.
						await settle(env.DB, lake, 'INTERNAL_ERROR', unixNow(), row.next_at).catch(() => {});
					}),
			),
		);
		await read();
	})();
	const late = Promise.withResolvers<void>();
	const timer = setTimeout(late.resolve, answerBudgetMs);
	await Promise.race([attempts, late.promise]);
	clearTimeout(timer);

	const now = unixNow();
	const answers = lakes.map((lake) => {
		const row = rows.find((row) => row.lake === lake.id);
		// Still due means it could not be claimed.
		const broken = !row || failed.has(lake.id) || row.next_at <= start;
		return { id: lake.id, ...describe(lake, row, broken, now) };
	});
	const keepUntil = Math.min(...answers.map(({ keepUntil }) => keepUntil));
	return {
		// Only now, since a slow notification server could hold the connections the gauges need.
		attempts: attempts.then(async () => {
			await Promise.all([
				...warnings.map((warning) => notify(env, warning)),
				...checked.map(({ lake, row }) => tellOfSilence(env, lake, row).catch(() => {})),
			]);
		}),
		body: {
			now: iso(now),
			lakes: Object.fromEntries(answers.map(({ id, level }) => [id, level])),
		},
		/** False when there can be a level we could not read, so that the answer would hide it. */
		complete: hasRead || lakes.every(({ id }) => rows.some((row) => row.lake === id)),
		maxAge: answers.some(({ level }) => level.error === 'INTERNAL_ERROR') ? null : keepUntil - now,
	};
}

async function readRows(db: D1Database) {
	return (await db.prepare('SELECT * FROM lakes').all<Row>()).results;
}

/**
 * The lakes whose next attempt is due, now marked as tried. One statement, so that of many
 * requests at once only one gets each lake. Each row still has the last level.
 */
async function claim(db: D1Database, lakes: Lake[], now: number) {
	const { results } = await db
		.prepare(
			`INSERT INTO lakes (lake, tried_at, next_at)
			SELECT value, ?1, ?1 + ${minInterval} FROM json_each(?2) WHERE true
			ON CONFLICT (lake) DO UPDATE
			SET tried_at = excluded.tried_at, next_at = excluded.next_at, settled_at = NULL
			WHERE next_at <= excluded.tried_at
			RETURNING *`,
		)
		.bind(now, JSON.stringify(lakes.map(({ id }) => id)))
		.all<Row>();
	return results.map((row) => ({ row, lake: lakes.find(({ id }) => id === row.lake)! }));
}

/** The sources that have failed after a time, and not answered since. */
async function failedSince(db: D1Database, lake: Lake, time: number) {
	const { results } = await db
		.prepare('SELECT source, station FROM sources WHERE lake = ? AND failed_at > ?')
		.bind(lake.id, time)
		.all<Origin>();
	return results;
}

async function noteFailure(db: D1Database, lake: Lake, source: Source, now: number) {
	await db
		.prepare(
			`INSERT INTO sources (lake, source, station, failed_at) VALUES (?, ?, ?, ?)
			ON CONFLICT DO UPDATE SET failed_at = excluded.failed_at`,
		)
		.bind(lake.id, source.kind, gaugeId(source), now)
		.run();
}

async function noteAnswer(db: D1Database, lake: Lake, source: Source, now: number) {
	await db
		.prepare(
			`INSERT INTO sources (lake, source, station, answered_at) VALUES (?, ?, ?, ?)
			ON CONFLICT DO UPDATE SET answered_at = excluded.answered_at, failed_at = NULL`,
		)
		.bind(lake.id, source.kind, gaugeId(source), now)
		.run();
}

/**
 * Asks the lake's sources in turn, until one gives a level. One that failed in the last hour is
 * left to rest. Adds a warning for each that fails, but not for one that has too few readings or old
 * ones, which is silence. Gives whether any was asked.
 */
async function refresh(env: Env, lake: Lake, held: Row, warnings: Notice[]) {
	let now = unixNow();
	const resting = await failedSince(env.DB, lake, now - defaultInterval);
	const sources = lake.gauge.sources.filter(
		(source) => !resting.some((row) => isFrom(source, row)),
	);
	let error: Trouble = 'UPSTREAM_UNAVAILABLE';
	for (const source of sources) {
		const since = now - history;
		const readings = await ask(source, since, env, upstreamBudgetMs / sources.length);
		// A reading can come while we wait for it.
		now = unixNow();
		if (typeof readings === 'string') {
			warnings.push(warn(lake, source, readings));
			await noteFailure(env.DB, lake, source, now);
			continue;
		}
		await append(env.DB, lake, source, readings, now);
		await noteAnswer(env.DB, lake, source, now);
		const log = await logged(env.DB, lake, source, now - history, now);
		// The answer alone counts, since the log still has what the gauge has withdrawn.
		const level = chooseLevel(readings, lake, now);
		if (level) {
			const next = nextAttempt(log, now);
			// A backup can run behind the source whose level we have, and does not take it back.
			const older = usable(lake, held, now) && !isFrom(source, held) && held.read_at > level.time;
			await (older
				? settle(env.DB, lake, null, now, next)
				: accept(env.DB, lake, source, level, now, next));
			return true;
		}
		error = 'READINGS_NOT_TRUSTED';
		// The gauge has withdrawn readings of our level, or cut its answer short, and we cannot tell
		// which. Or it has corrected them, or the water has fallen in a gap, and our level is too high.
		const from = JSON.parse(held.taken_from ?? 'null');
		const keeps =
			from &&
			stands(from, readings, since) &&
			!hasFallen({ time: held.read_at, feet: held.level_ft!, from }, readings, lake, now);
		const withdrawn = isFrom(source, held) && !keeps;
		const outside = isOutside(readings, lake, now);
		// Then the water has left our level since, whichever source that is from. An error beside it
		// would not do, as the app takes the level all the same. Without one, a phone drops the level
		// it has too, the next time it asks.
		const left = outside && readings.some(({ time }) => time <= now && time >= held.read_at);
		if (withdrawn || left) {
			// In the row itself, as an answer at the time limit is built from it.
			held.level_ft = null;
			await env.DB.prepare('UPDATE lakes SET level_ft = NULL WHERE lake = ?').bind(lake.id).run();
		}
		// With good values they would have done, so there are enough, and they are current.
		const good = readings.map(({ time }) => ({ time, feet: lake.level_ft.min }));
		if (chooseLevel(good, lake, now)) {
			const what = outside ? "outside the lake's range" : 'whose values failed the checks';
			warnings.push(warn(lake, source, `gave readings ${what}`));
			await noteFailure(env.DB, lake, source, now);
		}
	}
	await settle(env.DB, lake, error, now, now + defaultInterval);
	return sources.length > 0;
}

const warn = (lake: Lake, { kind, station }: Source, what: string): Notice => ({
	title: `Gauge trouble at ${lake.id}`,
	message: `The ${kind} source (${station}) of ${lake.id} ${what}.`,
	priority: 3,
	tags: ['warning'],
});

/**
 * Sends a critical notice when the log, as the attempt left it, has no reading from the last 24
 * hours. No other request can do so at the same time, since the next attempt is at least
 * `minInterval` away.
 */
async function tellOfSilence(env: Env, lake: Lake, row: Row) {
	if (!env.NTFY_URL || !env.NTFY_TOPIC) return;
	const now = unixNow();
	const last = await newest(env.DB, lake);
	if (last === null || last >= now - day) return;
	if (row.alerted_at !== null && row.alerted_at > now - day) return;
	const sent = await notify(env, {
		title: `No data for ${lake.id} in 24 hours`,
		message:
			`The newest reading of ${lake.id} is from ${iso(last)}. ` +
			'The address or the format of its gauges may have changed.',
		priority: 5,
		tags: ['rotating_light'],
	});
	// Only once it is taken, so that the next attempt sends it again otherwise.
	if (!sent) return;
	await env.DB.prepare('UPDATE lakes SET alerted_at = ? WHERE lake = ?').bind(now, lake.id).run();
}

/** Ends an attempt that leaves the level as it was. */
async function settle(
	db: D1Database,
	lake: Lake,
	error: Trouble | null,
	now: number,
	next: number,
) {
	await db
		.prepare('UPDATE lakes SET settled_at = ?, next_at = ?, error = ? WHERE lake = ?')
		.bind(now, next, error, lake.id)
		.run();
}

async function accept(
	db: D1Database,
	lake: Lake,
	source: Source,
	level: Level,
	now: number,
	next: number,
) {
	await db
		.prepare(
			`UPDATE lakes SET settled_at = ?, next_at = ?, error = NULL,
				level_ft = ?, read_at = ?, source = ?, station = ?, taken_from = ?
			WHERE lake = ?`,
		)
		.bind(
			now,
			next,
			level.feet,
			level.time,
			source.kind,
			gaugeId(source),
			JSON.stringify(level.from),
			lake.id,
		)
		.run();
}

const useUntil = (lake: Lake, row: Row) => row.read_at + lake.level_max_age_hours * hour;

const isFrom = (source: Source, row: Origin) =>
	source.kind === row.source && gaugeId(source) === row.station;

/** Whether the row has a level that can still be served. */
const usable = (lake: Lake, row: Row, now: number) =>
	row.level_ft !== null &&
	// The lake file can have changed since the level was taken.
	row.level_ft >= lake.level_ft.min &&
	row.level_ft <= lake.level_ft.max &&
	now <= useUntil(lake, row) &&
	// A source taken out of the lake file is no longer ours to pass on.
	lake.gauge.sources.some((source) => isFrom(source, row));

function describe(
	lake: Lake,
	row: Row | undefined,
	broken: boolean,
	now: number,
): { level: LakeLevel; keepUntil: number } {
	const unsettled = row?.settled_at === null;
	const underWay = !broken && unsettled && now < row.tried_at + minute;
	const trusted = row && usable(lake, row, now);
	let error = row?.error ?? (trusted || underWay ? null : 'UPSTREAM_UNAVAILABLE');
	let next = underWay ? row.tried_at + minute : (row?.next_at ?? 0);
	// An attempt that is neither settled nor under way was cut short.
	if (broken || (unsettled && !underWay)) {
		error = 'INTERNAL_ERROR';
		next = Math.max(next, now + minute);
	}
	const recheck = Math.max(next, now + minute);
	return {
		keepUntil: trusted ? Math.min(recheck, useUntil(lake, row)) : recheck,
		level: {
			...(trusted && {
				water: { level: row.level_ft!, unit: 'ft' },
				read_at: iso(row.read_at),
				source: row.source,
				use_until: iso(useUntil(lake, row)),
			}),
			...(error ? { error, try_again_after: iso(next) } : { refresh_after: iso(next) }),
		},
	};
}

const unixNow = () => Math.floor(Date.now() / 1000);

const iso = (time: number) => new Date(time * 1000).toISOString().replace('.000Z', 'Z');
