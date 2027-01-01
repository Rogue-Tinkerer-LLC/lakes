import {
	createExecutionContext,
	createScheduledController,
	waitOnExecutionContext,
} from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import worker from '../src/index';
import type { Lake } from '../src/lake';
import lakes from '../src/lakes';
import { levels } from '../src/levels';
import type { Reading } from '../src/reading';
import {
	at,
	day,
	filled,
	hour,
	iso,
	lake,
	minute,
	noon,
	readings,
	recorded,
	stateBody,
	stateLake,
	usaceBody,
	usgsBody,
} from './fixtures';
import clearCreek from './clear-creek.json';
import lakeIsabel from './lake-isabel.json';
import navajo from './navajo.json';
import pinewood from './pinewood.json';
import shadowMountain from './shadow-mountain.json';

/** What a service answers when asked for its readings since a time. */
type Answer = (since: number) => Response | Promise<Response>;

const down: Answer = () => new Response('', { status: 503 });
const quarter = 15 * minute;

/** What each service does when it is asked. */
let usgs: Answer;
let state: Answer;
let usace: Answer;
let asked: URL[];
let askedWith: RequestInit['headers'][];

/** What the notification server does, and what it was sent. */
let ntfy: (signal: AbortSignal) => Response | Promise<Response>;
let sent: {
	url: string;
	method: string;
	headers: object;
	redirect: string;
	body: Record<string, unknown>;
}[];

/** Three days up to now of a gauge read each quarter hour, whose readings are there at once. */
function feed(newest: number[] = [], rest = 4861.7) {
	const now = Math.floor(Date.now() / 1000);
	return readings({ now: now - (now % quarter), age: 0, newest, rest });
}

const gives =
	(body: (readings: Reading[]) => string, make: () => Reading[]): Answer =>
	(since) =>
		new Response(body(make().filter(({ time }) => time >= since)));

/** Moves the clock, with every gauge at 4861.7 ft but for the `newest` readings. */
function clock(time: number, newest?: number[]) {
	vi.setSystemTime(time * 1000);
	usgs = gives(usgsBody, () => feed(newest));
	state = gives(stateBody, () => feed(newest));
	usace = gives(usaceBody, () => feed(newest));
}

/**
 * When each attempt after the first one, at noon, is due: a minute after the next reading. That
 * minute is then the delay it knows of, so it is a minute later from there on.
 */
const attempt = (i: number) => noon + i * quarter + (i > 1 ? 2 : 1) * minute;

beforeEach(() => {
	vi.useFakeTimers({ toFake: ['Date'] });
	clock(noon);
	asked = [];
	askedWith = [];
	ntfy = () => new Response('{}');
	sent = [];
	vi.stubGlobal('fetch', async (url: string, init: RequestInit) => {
		const { hostname, searchParams } = new URL(url);
		if (hostname === 'ntfy.example') {
			const { method, headers, body, redirect, signal } = init;
			sent.push({
				url,
				method: method!,
				headers: headers!,
				redirect: redirect!,
				body: JSON.parse(body as string),
			});
			return ntfy(signal!);
		}
		asked.push(new URL(url));
		askedWith.push(init.headers);
		if (hostname === 'api.waterdata.usgs.gov') {
			return usgs(at(searchParams.get('datetime')!.replace('/..', '')));
		}
		if (hostname === 'cwms-data.usace.army.mil') return usace(at(searchParams.get('begin')!));
		const [month, date, year] = searchParams.get('startDate')!.split('/').map(Number);
		return state(Date.UTC(year, month - 1, date, 7) / 1000);
	});
});

afterEach(() => vi.useRealTimers());

const ask = async (...lakes: Lake[]) => (await levels(env, lakes)).body.lakes;
const askOne = async (one = lake) => (await ask(one))[one.id];
const hosts = () =>
	asked.map(({ hostname }) => (hostname === 'dwr.state.co.us' ? 'state' : 'usgs'));

/** The real database, but for the statements that match. */
const failing = (pattern: RegExp, times = Infinity) => {
	const prepare = (sql: string) => {
		if (pattern.test(sql) && times-- > 0) throw new Error('D1_ERROR: overloaded');
		return env.DB.prepare(sql);
	};
	return { ...env, DB: { prepare } as D1Database };
};

/** The same lake without the backup. */
const usgsLake = { ...lake, gauge: { ...lake.gauge, sources: lake.gauge.sources.slice(0, 1) } };

const trusted = {
	water: { level: 4861.7, unit: 'ft' },
	read_at: iso(noon),
	source: 'usgs',
	use_until: iso(noon + 7 * day),
};

describe('when it asks', () => {
	test('asks nothing again before the time it gave', async () => {
		const first = await askOne();
		vi.setSystemTime((attempt(1) - 1) * 1000);

		expect(await askOne()).toEqual(first);
		expect(first).toEqual({ ...trusted, refresh_after: iso(attempt(1)) });
		expect(asked).toHaveLength(1);
	});

	test('asks again at the time it gave', async () => {
		await askOne();
		clock(attempt(1), [4861.9, 4861.9, 4861.9, 4861.9, 4861.8]);

		expect(await askOne()).toEqual({
			water: { level: 4861.85, unit: 'ft' },
			read_at: iso(noon + quarter),
			source: 'usgs',
			use_until: iso(noon + quarter + 7 * day),
			refresh_after: iso(attempt(2)),
		});
		expect(asked).toHaveLength(2);
	});

	test('rests an hour after a failure', async () => {
		usgs = state = down;
		expect((await askOne()).try_again_after).toBe(iso(noon + hour));
		clock(noon + hour - 1);
		await askOne();
		expect(asked).toHaveLength(2);

		clock(noon + hour);
		expect(await askOne()).toMatchObject({ water: { level: 4861.7, unit: 'ft' } });
	});

	test('waits an hour when the spacing cannot be told', async () => {
		const uneven = feed().map(({ time, feet }, i) => ({ time: time - ((i * i) % 11) * 37, feet }));
		usgs = gives(usgsBody, () => uneven);

		expect(await askOne()).toMatchObject({
			water: { level: 4861.7, unit: 'ft' },
			refresh_after: iso(noon + hour),
		});
	});

	test('makes one attempt for many requests at once', async () => {
		const answers = await Promise.all(Array.from({ length: 10 }, () => askOne()));

		expect(asked).toHaveLength(1);
		expect(answers).toContainEqual({ ...trusted, refresh_after: iso(attempt(1)) });
	});

	test('sends a caller back in a minute while another request is asking', async () => {
		let release!: (response: Response) => void;
		usgs = () => new Promise((resolve) => (release = resolve));
		const first = askOne();
		while (asked.length === 0) await new Promise((resolve) => setTimeout(resolve, 1));

		// No level and no error: there is nothing yet, and nothing has failed.
		expect(await askOne()).toEqual({ refresh_after: iso(noon + minute) });
		release(new Response(usgsBody(feed())));
		expect(await first).toMatchObject({ water: { level: 4861.7, unit: 'ft' } });
		expect(asked).toHaveLength(1);
	});

	test('takes a reading that comes while it asks', async () => {
		vi.setSystemTime((noon - 1) * 1000);
		usgs = (since) => {
			clock(noon + 2);
			return usgs(since);
		};

		expect(await askOne()).toEqual({ ...trusted, refresh_after: iso(attempt(1)) });
	});

	test('gives each lake its own time', async () => {
		await askOne();
		clock(noon + 10 * minute);
		const answer = await ask(lake, stateLake);

		expect(asked).toHaveLength(2);
		expect(answer['test-lake'].refresh_after).toBe(iso(attempt(1)));
		// Its next is at 12:15, but no lake is asked twice within 15 minutes.
		expect(answer['state-lake'].refresh_after).toBe(iso(noon + 25 * minute));
	});
});

describe('with a caller every minute', () => {
	/**
	 * Follows a gauge whose readings appear some delay after their time. Gives the time of each
	 * attempt, and how long after it appeared each new reading was served.
	 */
	async function follow({
		start = noon,
		hours = 12,
		spacing = hour,
		delay = (() => 5 * minute) as (time: number) => number,
		/** When the answer also has a reading an hour ahead of the last one. */
		ahead = 0,
	}) {
		const gauge = { ...usgsLake.gauge, min_readings: 48 };
		usgs = gives(usgsBody, () => {
			const now = Date.now() / 1000;
			const there = readings({
				now: noon + 2 * day,
				age: 0,
				step: spacing,
				count: (6 * day) / spacing,
			}).filter(({ time }) => time + delay(time) <= now);
			const last = there.at(-1)!;
			return now === ahead ? [...there, { ...last, time: last.time + hour }] : there;
		});
		const attempts: number[] = [];
		const waits = new Map<number, number>();
		for (let time = start; time < start + hours * hour; time += minute) {
			vi.setSystemTime(time * 1000);
			asked = [];
			const read = at((await askOne({ ...usgsLake, gauge })).read_at!);
			if (asked.length > 0) attempts.push(time);
			if (!waits.has(read)) waits.set(read, time - read - delay(read));
		}
		// The first attempt finds what was there before.
		return { attempts, waits: [...waits].slice(1) };
	}

	const apart = (times: number[]) => times.slice(1).map((time, i) => time - times[i]);

	test.each([0, 20, 40, 50])(
		'serves each reading of an hourly gauge soon, first asked at 12:%i',
		async (first) => {
			// Longer than a day, after which a delay it has seen no longer counts.
			const { attempts, waits } = await follow({ start: noon + first * minute, hours: 30 });

			expect(waits.length).toBeGreaterThanOrEqual(29);
			expect(Math.max(...waits.map(([, wait]) => wait))).toBeLessThanOrEqual(16 * minute);
			expect(Math.min(...apart(attempts))).toBeGreaterThanOrEqual(quarter);
			// Hardly more than one for each reading.
			expect(attempts.length).toBeLessThanOrEqual(waits.length + 6);
		},
	);

	test('asks a 15-minute gauge once for each reading', async () => {
		const { attempts, waits } = await follow({ spacing: quarter });

		expect(waits.length).toBeGreaterThanOrEqual(12 * 4 - 2);
		expect(attempts.length).toBeLessThanOrEqual(waits.length + 2);
		expect(Math.max(...waits.map(([, wait]) => wait))).toBeLessThanOrEqual(16 * minute);
		expect(Math.min(...apart(attempts))).toBeGreaterThanOrEqual(quarter);
	});

	test('asks no more often after a reading dated in the future', async () => {
		const start = noon + 6 * minute;
		const usual = await follow({ start, hours: 30 });
		// The 13:00 is not there yet at 13:01, and comes with the 14:00 at 13:16.
		const ahead = noon + 76 * minute;
		expect(usual.attempts.slice(1, 3)).toEqual([ahead - quarter, ahead]);
		await env.DB.batch(
			['readings', 'lakes', 'sources'].map((t) => env.DB.prepare(`DELETE FROM ${t}`)),
		);
		const { attempts } = await follow({ start, hours: 30, ahead });

		expect(attempts).toHaveLength(usual.attempts.length);
	});

	test('serves a late reading within 15 minutes of when it appears', async () => {
		const late = noon + 4 * hour;
		const { attempts, waits } = await follow({
			delay: (time) => (time === late ? 42 : 5) * minute,
		});

		expect(new Map(waits).get(late)).toBeLessThanOrEqual(quarter);
		expect(new Map(waits).get(late + hour)).toBeLessThanOrEqual(16 * minute);
		expect(Math.min(...apart(attempts))).toBeGreaterThanOrEqual(quarter);
	});
});

test('asks at once, and once, for the first caller in 6 hours', async () => {
	await askOne();
	clock(noon + 6 * hour);
	asked = [];

	expect(await askOne()).toMatchObject({ read_at: iso(noon + 6 * hour) });
	expect(asked).toHaveLength(1);
});

test('always asks for the 3 days the checks use', async () => {
	await askOne();
	clock(attempt(1));
	usgs = down;
	await askOne();

	expect(asked.map(({ search }) => search.match(/2027-05-29T|5%2F29%2F2027/)?.[0])).toEqual([
		'2027-05-29T',
		'2027-05-29T',
		'5%2F29%2F2027',
	]);
});

test('believes the correction of a fault as soon as the gauge gives it', async () => {
	// 48 hours low, and corrected 19 hours after it ends.
	const start = noon + 18 * hour;
	const end = start + 48 * hour;
	const fixed = end + 19 * hour;
	for (let time = noon; time < fixed; time += hour) {
		const good = Math.max(0, (time - end) / quarter);
		const bad = Math.max(0, (time - start) / quarter - good);
		clock(time, [...filled(good, 4861.7), ...filled(bad, 4811.7)]);
		await askOne(usgsLake);
	}
	clock(fixed);

	expect(await askOne(usgsLake)).toMatchObject({
		water: { level: 4861.7, unit: 'ft' },
		read_at: iso(fixed),
	});
});

test('forgets a reading the gauge has withdrawn', async () => {
	await askOne(usgsLake);
	// Two hours 2.5 ft low, then nothing more.
	const low = noon + 2 * hour;
	clock(low, filled(8, 4859.2));
	expect(await askOne(usgsLake)).toMatchObject({
		water: { level: 4859.2, unit: 'ft' },
		read_at: iso(low),
	});

	clock(low + hour);
	usgs = gives(usgsBody, () => feed().filter(({ time }) => time <= noon));
	expect(await askOne(usgsLake)).toMatchObject({
		water: { level: 4861.7, unit: 'ft' },
		read_at: iso(noon),
	});
});

describe('when an answer has only the last hours', () => {
	/** Two days of normal answers, then one with only its last readings. */
	async function cutOff(hours: number, newest?: number[]) {
		for (let time = noon; time < noon + 2 * day; time += hour) {
			clock(time);
			await askOne(usgsLake);
		}
		clock(noon + 2 * day, newest);
		usgs = gives(usgsBody, () => feed(newest).slice(-hours * 4));
		return askOne(usgsLake);
	}

	test('serves no level when the last one is from a reading it no longer has', async () => {
		expect(await cutOff(1 / 2)).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(noon + 2 * day + hour),
		});
		clock(noon + 2 * day + hour);
		expect(await askOne(usgsLake)).toMatchObject({ water: { level: 4861.7, unit: 'ft' } });
	});

	test.each<[string, number[]?]>([
		['as before'],
		['50 ft low since then', filled(4, 4811.7)],
		// The level served is then too low, if anything.
		['corrected upward', filled(12, 4863.7)],
	])(
		'keeps the last level while it still has the readings of it, with values %s',
		async (_, newest) => {
			expect(await cutOff(3, newest)).toMatchObject({
				water: { level: 4861.7, unit: 'ft' },
				read_at: iso(noon + 2 * day - hour),
				error: 'READINGS_NOT_TRUSTED',
			});
		},
	);

	test('serves no level once the readings of the last one are corrected downward', async () => {
		expect(await cutOff(3, filled(12, 4859.7))).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(noon + 2 * day + hour),
		});
	});

	test('keeps the last level through a fault, if what was withdrawn came before it', async () => {
		const spike = { time: noon - 5 * minute, feet: 4870 };
		usgs = gives(usgsBody, () => [...feed(), spike]);
		await askOne(usgsLake);
		clock(attempt(1));
		await askOne(usgsLake);
		const held = { water: { level: 4861.7, unit: 'ft' }, read_at: iso(noon + quarter) };
		clock(noon + 5 * hour + quarter, filled(20, 4811.7));

		expect(await askOne(usgsLake)).toMatchObject({ ...held, error: 'READINGS_NOT_TRUSTED' });
	});

	test('serves no level when only the newest it was taken from is left', async () => {
		await askOne(usgsLake);
		clock(attempt(1));
		usgs = gives(usgsBody, () => [{ time: noon, feet: 4859.7 }]);

		expect(await askOne(usgsLake)).not.toHaveProperty('water');
	});

	test('keeps the last level of a gauge that is silent, as its readings grow old', async () => {
		await askOne(usgsLake);
		const readings = feed();
		usgs = gives(usgsBody, () => readings);
		for (const time of [noon + 30 * hour, noon + 3 * day - 2 * minute]) {
			vi.setSystemTime(time * 1000);
			expect(await askOne(usgsLake)).toMatchObject({ ...trusted, error: 'READINGS_NOT_TRUSTED' });
		}
	});

	test('never counts a withdrawn reading again, once the answer starts after it', async () => {
		await askOne(usgsLake);
		clock(noon + 2 * hour, filled(8, 4859.2));
		await askOne(usgsLake);
		// Withdrawn, and the level goes back.
		clock(noon + 3 * hour);
		usgs = gives(usgsBody, () => feed().filter(({ time }) => time <= noon));
		expect(await askOne(usgsLake)).toMatchObject({ water: { level: 4861.7, unit: 'ft' } });
		// Then one new reading, and nothing before it.
		clock(noon + 4 * hour);
		usgs = gives(usgsBody, () => feed().slice(-1));

		expect(await askOne(usgsLake)).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(noon + 5 * hour),
		});
	});

	test('takes a backup older than the level that is withdrawn', async () => {
		await askOne();
		clock(noon + hour);
		usgs = gives(usgsBody, () => feed().slice(-1));
		state = gives(stateBody, () => feed([], 4860.5).slice(0, -16));

		expect(await askOne()).toMatchObject({
			water: { level: 4860.5, unit: 'ft' },
			source: 'state',
			read_at: iso(noon - 3 * hour),
		});
	});

	test('refuses it when there is no last level', async () => {
		usgs = gives(usgsBody, () => feed().slice(-24));

		expect(await askOne(usgsLake)).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(noon + hour),
		});
	});
});

test.each<[string, () => Reading[], object]>([
	// It no longer has what the level was taken from.
	['is cut off', () => feed().slice(0, 100), { error: 'READINGS_NOT_TRUSTED' }],
	['is empty', () => [], { ...trusted, error: 'UPSTREAM_UNAVAILABLE' }],
])('recovers an hour after an answer %s', async (_, make, answer) => {
	await askOne(usgsLake);
	clock(attempt(1));
	usgs = gives(usgsBody, make);
	expect(await askOne(usgsLake)).toEqual({ ...answer, try_again_after: iso(attempt(1) + hour) });

	clock(attempt(1) + hour);
	expect(await askOne(usgsLake)).toMatchObject({
		water: { level: 4861.7, unit: 'ft' },
		read_at: iso(noon + hour + quarter),
	});
});

describe('the order of sources', () => {
	test('leaves the second alone when the first gives a level', async () => {
		await askOne();

		expect(hosts()).toEqual(['usgs']);
	});

	test.each<[string, Answer]>([
		['is down', down],
		['has no readings', () => new Response('{"features": []}')],
		['has too few readings', gives(usgsBody, () => feed().slice(-100))],
		['sticks on a wrong value', gives(usgsBody, () => feed(filled(20, 4766.9)))],
		['sends its no-data value', gives(usgsBody, () => feed([], -999999))],
	])('asks the second when the first %s, and goes by its times', async (_, answer) => {
		usgs = answer;

		expect(await askOne()).toEqual({
			...trusted,
			source: 'state',
			refresh_after: iso(attempt(1)),
		});
		expect(hosts()).toEqual(['usgs', 'state']);
	});

	describe('when the second runs 4 hours behind the first', () => {
		const behind = gives(stateBody, () => feed([], 4860.5).slice(0, -16));

		test('keeps the newer level, with no error, since a source gave one', async () => {
			await askOne();
			clock(attempt(1));
			usgs = down;
			state = behind;

			const answer = await askOne();
			expect(answer).toMatchObject(trusted);
			expect(answer).not.toHaveProperty('error');
		});

		test('takes the level of the backup once the held one is too old', async () => {
			await askOne();
			clock(noon + 7 * day + 1);
			usgs = down;
			state = behind;

			expect(await askOne()).toMatchObject({
				water: { level: 4860.5, unit: 'ft' },
				source: 'state',
			});
		});

		test('takes the older level once the newer is outside a changed range', async () => {
			usgs = gives(usgsBody, () => feed([], 4895));
			await askOne();
			clock(attempt(1));
			usgs = down;
			state = behind;

			expect(await askOne({ ...lake, level_ft: { min: 4751.4, max: 4890 } })).toMatchObject({
				water: { level: 4860.5, unit: 'ft' },
				source: 'state',
			});
		});

		test('takes the older level once the first is out of the lake file', async () => {
			await askOne();
			clock(attempt(1));
			state = behind;
			const sources = lake.gauge.sources.slice(1);

			expect(await askOne({ ...lake, gauge: { ...lake.gauge, sources } })).toMatchObject({
				water: { level: 4860.5, unit: 'ft' },
				source: 'state',
			});
		});
	});

	test('lets the first rest an hour after it fails, while the second goes on', async () => {
		const asks = [];
		for (let time = noon; time <= attempt(8); time += minute) {
			clock(time);
			usgs = time < noon + 2 * hour ? down : usgs;
			asked = [];
			const { read_at, source } = await askOne();
			if (asked.length > 0) asks.push([iso(time).slice(11, 16), ...hosts()]);
			if (asked.length > 0) expect(read_at).toBe(iso(time - (time % quarter)));
			expect(source).toBe(time < attempt(8) ? 'state' : 'usgs');
		}

		expect(asks).toEqual([
			['12:00', 'usgs', 'state'],
			['12:16', 'state'],
			['12:32', 'state'],
			['12:47', 'state'],
			['13:02', 'usgs', 'state'],
			['13:17', 'state'],
			['13:32', 'state'],
			['13:47', 'state'],
			['14:02', 'usgs'],
		]);
	});

	test('gives the second all 7 seconds while the first rests', async () => {
		usgs = down;
		await askOne();
		clock(attempt(1));
		const timeout = vi.spyOn(AbortSignal, 'timeout');
		await askOne();

		expect(timeout.mock.calls).toEqual([[7000]]);
	});

	test.each([
		['too few', () => feed().slice(-100)],
		['too old', () => feed().slice(0, -90)],
	])('does not rest one whose readings are %s', async (_, make) => {
		usgs = gives(usgsBody, make);
		await askOne();
		clock(attempt(1));

		expect(await askOne()).toMatchObject({ source: 'usgs' });
	});

	test('rests one an hour whose values fail the checks', async () => {
		const asks = [];
		for (let time = noon; time <= noon + hour + 2 * minute; time += minute) {
			clock(time);
			usgs = gives(usgsBody, () => feed(filled(20, 4766.9)));
			asked = [];
			expect(await askOne()).toMatchObject({ water: trusted.water, source: 'state' });
			if (asked.length > 0) asks.push([iso(time).slice(11, 16), ...hosts()]);
		}

		expect(asks).toEqual([
			['12:00', 'usgs', 'state'],
			['12:16', 'state'],
			['12:32', 'state'],
			['12:47', 'state'],
			['13:02', 'usgs', 'state'],
		]);
	});

	test('is the order the lake gives', async () => {
		usgs = state = down;
		const sources: Lake['gauge']['sources'] = [
			{ kind: 'state', station: 'FIRST' },
			{ kind: 'usgs', station: 'SECOND', parameter: '00001' },
			{ kind: 'state', station: 'THIRD' },
		];
		await askOne({ ...lake, gauge: { ...lake.gauge, sources } });

		expect(
			asked.map(
				({ searchParams }) =>
					searchParams.get('abbrev') ?? searchParams.get('monitoring_location_id'),
			),
		).toEqual(['FIRST', 'SECOND', 'THIRD']);
	});

	test('shares 7 seconds between them', async () => {
		usgs = state = down;
		const timeout = vi.spyOn(AbortSignal, 'timeout');
		await ask(lake, stateLake);

		expect(timeout.mock.calls.flat().sort()).toEqual([3500, 3500, 7000]);
	});
});

describe('when every upstream is down', () => {
	test('says so, with no level when there never was one', async () => {
		usgs = state = down;

		expect(await askOne()).toEqual({
			error: 'UPSTREAM_UNAVAILABLE',
			try_again_after: iso(noon + hour),
		});
	});

	test('keeps the last level and its own time, until it is too old', async () => {
		await askOne();
		for (const time of [attempt(1), noon + 2 * day, noon + 7 * day]) {
			clock(time);
			usgs = state = down;

			expect(await askOne()).toEqual({
				...trusted,
				error: 'UPSTREAM_UNAVAILABLE',
				try_again_after: iso(time + hour),
			});
		}

		vi.setSystemTime((noon + 7 * day + 1) * 1000);
		expect(await askOne()).toEqual({
			error: 'UPSTREAM_UNAVAILABLE',
			try_again_after: iso(noon + 7 * day + hour),
		});
	});

	test('does not take the other lakes along', async () => {
		usgs = down;
		const answer = await ask(usgsLake, stateLake);

		expect(answer['test-lake'].error).toBe('UPSTREAM_UNAVAILABLE');
		expect(answer['state-lake']).toMatchObject({
			water: { level: 4861.7, unit: 'ft' },
			source: 'state',
		});
	});
});

describe('when our database fails', () => {
	test('for one lake, answers for the others and lets nobody keep it', async () => {
		const broken = failing(/INSERT INTO readings/, 1);
		const { body, maxAge } = await levels(broken, [lake, stateLake]);

		expect(body.lakes['test-lake']).toEqual({
			error: 'INTERNAL_ERROR',
			try_again_after: iso(noon + quarter),
		});
		expect(body.lakes['state-lake']).toMatchObject({ water: { level: 4861.7, unit: 'ft' } });
		expect(body.lakes['state-lake']).not.toHaveProperty('error');
		expect(maxAge).toBeNull();

		clock(noon + quarter);
		expect(await askOne()).toMatchObject({
			water: { level: 4861.7, unit: 'ft' },
			read_at: iso(noon + quarter),
		});
	});

	test('says so to every caller until the next attempt', async () => {
		await askOne();
		clock(attempt(1));
		const trouble = {
			...trusted,
			error: 'INTERNAL_ERROR',
			try_again_after: iso(attempt(1) + quarter),
		};
		const broken = failing(/INSERT INTO readings/);
		expect((await levels(broken, [lake])).body.lakes['test-lake']).toEqual(trouble);

		for (const after of [0, 10, minute, quarter - 1]) {
			vi.setSystemTime((attempt(1) + after) * 1000);
			const { body, maxAge } = await levels(env, [lake]);
			expect(body.lakes['test-lake'], `${after} s later`).toEqual(trouble);
			expect(maxAge).toBeNull();
		}
		expect(asked).toHaveLength(2);

		clock(attempt(1) + quarter);
		expect(await askOne()).not.toHaveProperty('error');
	});

	test('keeps serving the last level beside the error', async () => {
		await askOne();
		clock(attempt(1));
		const { body } = await levels(failing(/UPDATE lakes/), [lake]);

		expect(body.lakes['test-lake']).toEqual({
			...trusted,
			error: 'INTERNAL_ERROR',
			try_again_after: iso(attempt(1) + quarter),
		});
	});

	test('while claiming, says so only of the lakes that are due', async () => {
		await askOne();
		vi.setSystemTime((noon + minute) * 1000);
		const { body } = await levels(failing(/INSERT INTO lakes/), [lake, stateLake]);

		expect(body.lakes['test-lake']).toEqual({ ...trusted, refresh_after: iso(attempt(1)) });
		expect(body.lakes['state-lake']).toEqual({
			error: 'INTERNAL_ERROR',
			try_again_after: iso(noon + 2 * minute),
		});
	});

	test('says so of an attempt that never ended', async () => {
		usgs = () => new Promise(() => {});
		void askOne();
		while (asked.length === 0) await new Promise((resolve) => setTimeout(resolve, 1));
		clock(noon + 2 * minute);

		expect(await askOne()).toEqual({
			error: 'INTERNAL_ERROR',
			try_again_after: iso(noon + quarter),
		});
	});
});

describe('when a gauge says the lake is 50 ft low from 12:15', () => {
	/** The answers to a caller who asks at every time it is given, by the time asked. */
	async function follow(until: number, faultEnd = Infinity) {
		const answers = new Map<number, Awaited<ReturnType<typeof askOne>>>();
		for (let time = noon; time <= until;) {
			const good = Math.max(0, Math.floor((time - faultEnd) / quarter));
			const bad = Math.floor((time - noon) / quarter) - good;
			clock(time, [...filled(good, 4861.7), ...filled(bad, 4811.7)]);
			const answer = await askOne();
			answers.set(time, answer);
			time = at((answer.refresh_after ?? answer.try_again_after)!);
		}
		return answers;
	}

	test('logs it, keeps the last level, and recovers', async () => {
		const answers = await follow(noon + 8 * hour + 2 * minute, noon + 6 * hour);

		// The middle of the last 8 is good until the 4th bad one.
		const last = {
			...trusted,
			read_at: iso(noon + 45 * minute),
			use_until: iso(noon + 45 * minute + 7 * day),
		};
		expect(answers.get(attempt(3))).toEqual({ ...last, refresh_after: iso(attempt(4)) });
		for (let i = 1; i <= 7; i++) {
			const time = noon + i * hour + 2 * minute;
			expect(answers.get(time)).toEqual({
				...last,
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(time + hour),
			});
		}
		const recovered = answers.get(noon + 8 * hour + 2 * minute);
		expect(recovered).toMatchObject({
			water: { level: 4861.7, unit: 'ft' },
			read_at: iso(noon + 8 * hour),
		});
		expect(recovered).not.toHaveProperty('error');

		const low = 'SELECT count(*) AS n FROM readings WHERE source = ? AND feet = 4811.7';
		expect(await env.DB.prepare(low).bind('usgs').first('n')).toBe(24);
	});

	test('accepts it after a day and a half, since it must be real', async () => {
		const answers = await follow(noon + 37 * hour + 2 * minute);

		expect(answers.get(noon + 36 * hour + 2 * minute)).toMatchObject({
			water: { level: 4861.7, unit: 'ft' },
			error: 'READINGS_NOT_TRUSTED',
		});
		const accepted = answers.get(noon + 37 * hour + 2 * minute);
		expect(accepted).toMatchObject({
			water: { level: 4811.7, unit: 'ft' },
			read_at: iso(noon + 37 * hour),
		});
		expect(accepted).not.toHaveProperty('error');
	});
});

test('believes a correction of a logged reading', async () => {
	clock(noon, filled(20, 4811.7));
	expect(await askOne()).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });

	clock(noon + hour);
	expect(await askOne()).toMatchObject({
		water: { level: 4861.7, unit: 'ft' },
		read_at: iso(noon + hour),
	});
});

test.each([
	{ min: 4751.4, max: 4861.6 },
	{ min: 4861.8, max: 4898.7 },
])('stops serving a level outside a changed range of $min to $max ft', async (level_ft) => {
	await askOne();

	expect(await askOne({ ...lake, level_ft })).toEqual({
		error: 'UPSTREAM_UNAVAILABLE',
		try_again_after: iso(attempt(1)),
	});
});

test('stops asking and serving a source taken out of the lake file', async () => {
	usgs = down;
	expect(await askOne()).toMatchObject({ water: { level: 4861.7, unit: 'ft' }, source: 'state' });

	expect(await askOne(usgsLake)).not.toHaveProperty('water');
	clock(noon + hour);
	usgs = down;
	asked = [];
	expect(await askOne(usgsLake)).not.toHaveProperty('water');
	expect(hosts()).toEqual(['usgs']);
});

test('still counts what was logged under the station alone, once migrated', async () => {
	const navajoLake = lakes.find(({ id }) => id === 'navajo')!;
	usace = gives(usaceBody, () => feed([], 6076.6));
	await ask(lake, navajoLake);
	const stored = async () =>
		Promise.all(
			[
				'SELECT * FROM readings ORDER BY id',
				'SELECT * FROM sources ORDER BY lake',
				'SELECT * FROM lakes ORDER BY lake',
			].map(async (sql) => (await env.DB.prepare(sql).all()).results),
		);
	const now = await stored();
	const served = await ask(lake, navajoLake);
	// As the version before the migration wrote them.
	await env.DB.batch(
		['readings', 'sources', 'lakes'].flatMap((table) => [
			env.DB.prepare(`UPDATE ${table} SET station = 'USGS-07099350' WHERE source = 'usgs'`),
			env.DB.prepare(
				`UPDATE ${table} SET station = 'Navajo.Elev.Inst.1Hour.0.DCP-rev' WHERE source = 'usace'`,
			),
		]),
	);
	expect(await stored()).not.toEqual(now);

	const migration = env.TEST_MIGRATIONS.find(({ name }) => name.startsWith('0003'))!;
	await env.DB.batch(migration.queries.map((sql) => env.DB.prepare(sql)));

	expect(await stored()).toEqual(now);
	expect(await ask(lake, navajoLake)).toEqual(served);
	expect(asked).toHaveLength(2);
});

describe.each([
	{
		id: 'clear-creek',
		gauge: clearCreek,
		zero: 8831.2,
		// What the gauge says, and the elevation of that.
		level: [14.41, 8845.61],
		lowest: [8, 8839.2],
		highest: [51.8, 8883],
		jump: 4,
		hours: 24,
	},
	{
		id: 'lake-isabel',
		gauge: lakeIsabel,
		zero: 8403.5,
		level: [73.005, 8476.505],
		lowest: [50, 8453.5],
		highest: [74, 8477.5],
		jump: 2,
		hours: 24,
	},
	{
		id: 'pinewood',
		gauge: pinewood,
		// It reads elevations. The water had risen 9.69 ft by the jump measure.
		zero: 0,
		level: [6572.625, 6572.625],
		lowest: [6556, 6556],
		highest: [6581, 6581],
		jump: 18,
		hours: 3,
	},
])('for $id', ({ id, gauge, zero, level, lowest, highest, jump, hours }) => {
	const one = lakes.find((lake) => lake.id === id)!;
	const real = recorded(gauge);
	const last = real.at(-1)!.time;
	const spacing = gauge.step_minutes * minute;
	/** Three days of it at 20 ft over its lowest level, but for the newest 8. */
	const steady = (newest: number) =>
		gives(stateBody, () =>
			readings({
				now: last,
				age: 0,
				step: spacing,
				count: (3 * day) / spacing,
				rest: lowest[0] + 20,
				newest: filled(8, newest),
			}),
		);

	beforeEach(() => {
		vi.setSystemTime(last * 1000);
		state = gives(stateBody, () => real);
	});

	test('serves what its gauge read, as an elevation', async () => {
		expect(level[0] + zero).toBeCloseTo(level[1], 6);
		expect(await askOne(one)).toMatchObject({
			water: { level: level[1], unit: 'ft' },
			read_at: iso(last),
			source: 'state',
			use_until: iso(last + hours * hour),
		});
		expect(asked.map(({ searchParams }) => searchParams.get('abbrev'))).toEqual([gauge.station]);
	});

	test('drops the level when its life ends', async () => {
		await askOne(one);
		state = down;
		vi.setSystemTime((last + hours * hour) * 1000);
		expect(await askOne(one)).toMatchObject({ water: { level: level[1], unit: 'ft' } });
		vi.setSystemTime((last + hours * hour + 1) * 1000);
		expect(await askOne(one)).not.toHaveProperty('water');
	});

	test.each([
		['lowest', lowest, -0.1],
		['highest', highest, 0.1],
	])('takes its %s level, and none past it', async (_, [feet, elevation], past) => {
		const all = (feet: number) => gives(stateBody, () => real.map(({ time }) => ({ time, feet })));
		state = all(feet + past);
		expect(await askOne(one)).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });

		await env.DB.batch(['lakes', 'sources'].map((table) => env.DB.prepare(`DELETE FROM ${table}`)));
		state = all(feet);
		expect(await askOne(one)).toMatchObject({ water: { level: elevation, unit: 'ft' } });
	});

	test('takes a change of up to its limit', async () => {
		const rest = lowest[0] + 20;
		state = steady(rest - jump - 0.1);
		expect(await askOne(one)).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });

		await env.DB.batch(['lakes', 'sources'].map((table) => env.DB.prepare(`DELETE FROM ${table}`)));
		state = steady(rest - jump + 0.1);
		const { water } = await askOne(one);
		expect(water!.level).toBeCloseTo(rest - jump + 0.1 + zero, 6);
	});
});

describe('for Pinewood, read every 5 minutes', () => {
	const lake = lakes.find(({ id }) => id === 'pinewood')!;
	const real = recorded(pinewood);
	const last = real.at(-1)!.time;
	/** As the state's service pages: 50,000 rows unless it is asked for another number. */
	const paged = (readings: Reading[]): Answer =>
		gives(stateBody, () =>
			readings.slice(0, Number(asked.at(-1)!.searchParams.get('pageSize') ?? 50_000)),
		);

	beforeEach(() => vi.setSystemTime(last * 1000));

	test('gets all 3 days in one answer', async () => {
		state = paged(real);
		expect(await askOne(lake)).toMatchObject({ water: { level: 6572.625, unit: 'ft' } });

		expect(asked).toHaveLength(1);
		const { results } = await env.DB.prepare('SELECT read_at FROM readings').all();
		expect(results).toHaveLength(real.length);
		expect(real.filter(({ time }) => time > last - 3 * day)).toHaveLength(864);
	});

	test('needs 2 days of them', async () => {
		state = paged(real.slice(-575));
		expect(await askOne(lake)).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });

		vi.setSystemTime((last + hour) * 1000);
		state = paged(real.slice(-576));
		expect(await askOne(lake)).toMatchObject({ water: { level: 6572.625, unit: 'ft' } });
	});
});

describe('after a gap in the readings', () => {
	const pinewoodLake = lakes.find(({ id }) => id === 'pinewood')!;
	const step = 5 * minute;
	// Its real fall of 1.3 ft an hour, down to 6556.32 ft, after days at the level it starts from.
	const fall = recorded(pinewood).slice(0, 240);
	const end = fall.at(-1)!.time;
	const flat = Array.from({ length: 800 }, (_, i) => ({
		time: fall[0].time - (800 - i) * step,
		feet: fall[0].feet,
	}));

	/** Asks for Pinewood when its gauge has given all it read up to now but for a gap. */
	function askAfter(gap: number, now = end) {
		vi.setSystemTime(now * 1000);
		state = gives(stateBody, () =>
			[...flat, ...fall].filter(({ time }) => time <= now && (time <= end - gap || time >= end)),
		);
		return askOne(pinewoodLake);
	}

	test('takes the level of the same fall with no gap', async () => {
		expect(await askAfter(0)).toMatchObject({ water: { level: 6556.605 } });
	});

	test.each([1, 3, 8])('takes no level from before one of %i hours', async (hours) => {
		expect(await askAfter(hours * hour)).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(end + hour),
		});
	});

	test.each([1, 2])('drops a level from before one of %i hours, if lower since', async (hours) => {
		const before = end - hours * hour;
		const held = await askAfter(0, before);
		expect(held).toMatchObject({ read_at: iso(before) });

		expect(await askAfter(hours * hour)).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(end + hour),
		});
	});

	test('keeps a level from before one if the water is no lower since', async () => {
		const before = end - hour;
		const held = await askAfter(0, before);
		const readings = [...flat, ...fall].filter(({ time }) => time <= before);
		vi.setSystemTime(end * 1000);
		state = gives(stateBody, () => [...readings, { time: end, feet: held.water!.level }]);

		expect(await askOne(pinewoodLake)).toMatchObject({
			water: held.water,
			read_at: held.read_at,
			error: 'READINGS_NOT_TRUSTED',
		});
	});

	test.each([0, 6])('takes none from 4 of the newest 8 after one of %i hours', async (hours) => {
		// The other 4 are out of range, and yet the median of all 8 is in it.
		vi.setSystemTime(end * 1000);
		const newest = [6555.75, 6555.75, 6555.75, 6555.75, 6556.29, 6556.29, 6556.29, 6556.29].map(
			(feet, i) => ({ time: end - (7 - i) * step, feet }),
		);
		const before = [...flat, ...fall].filter(({ time }) => time <= end - hours * hour - 8 * step);
		state = gives(stateBody, () => [...before, ...newest]);

		expect(await askOne(pinewoodLake)).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(end + hour),
		});
	});

	test('serves a level while Shadow Mountain reads hourly for 5 days', async () => {
		const shadow = lakes.find(({ id }) => id === 'shadow-mountain')!;
		// February 15 to 25, 2026: each quarter hour, but hourly from the 18th to the 23rd.
		const real = recorded(shadowMountain);
		state = gives(stateBody, () => real.filter(({ time }) => time <= Date.now() / 1000));
		const last = real.at(-1)!.time;
		const without: string[] = [];
		const held: string[] = [];
		for (let time = real[0].time + 3 * day; time < last; time += quarter) {
			vi.setSystemTime(time * 1000);
			const answer = await askOne(shadow);
			if (!answer.water) without.push(iso(time));
			else if (answer.error) held.push(iso(time));
		}

		// An hour, from the second hourly reading to the third, which shows the new pace.
		expect(without).toEqual(
			[15, 30, 45, 60].map((past) => iso(at('2026-02-18T21:00:00Z') + past * minute)),
		);
		// The last one from before, while the 3 days have too few readings for a new one.
		expect([held[0], held.at(-1)]).toEqual(['2026-02-20T04:30:00Z', '2026-02-25T05:15:00Z']);
	});

	describe('when the gauge changes its pace', () => {
		const one = lakes.find(({ id }) => id === 'lake-isabel')!;
		const [{ zero_ft }] = one.gauge.sources;
		/** Gives its readings at some minutes before noon, newest first, and what came before them. */
		function give(
			minutes: number[],
			spacing: number,
			feet: (minutes: number) => number = () => 8460,
		) {
			vi.setSystemTime(noon * 1000);
			const first = minutes.at(-1)!;
			const before = Array.from({ length: 300 }, (_, i) => first + (i + 1) * spacing);
			state = gives(stateBody, () =>
				[...minutes, ...before]
					.map((ago) => ({ time: noon - Math.round(ago * minute), feet: feet(ago) - zero_ft! }))
					.reverse(),
			);
			return askOne(one);
		}

		test.each([
			['to 20 minutes', [0, 20, 40, 60, 80]],
			['to half an hour', [0, 30, 60, 90, 120]],
			['to an hour', [0, 60, 120, 180, 240]],
			['to an hour, 3 readings ago', [0, 60, 120, 180]],
			['to 2 hours', [0, 120, 240, 360, 480]],
			['to 5 minutes', [0, 5, 10, 15, 20]],
		])('has a level within 5 readings of a change %s', async (_, minutes) => {
			expect((await give(minutes, 15)).water!.level).toBeCloseTo(8460, 6);
		});

		test.each([
			['1 reading after it, and 2 finer before', [0, 300, 315, 330]],
			['1 reading after it, and 1 finer before', [0, 300, 315]],
			['2 readings after it', [0, 15, 315, 330, 345]],
			['4 readings after it', [0, 15, 30, 45, 345, 360, 375]],
		])(
			'takes none from before a gap when an hourly one turned finer, with %s',
			async (_, minutes) => {
				const answer = await give(minutes, 60, (ago) => (ago >= 300 ? 8461 : 8460));

				expect(answer).not.toHaveProperty('water');
			},
		);

		test.each([
			['a few seconds off', [0.1, 14.9, 30.05, 44.9, 60.1, 74.95]],
			['one that is late', [0, 10, 30, 45]],
			['two a minute apart', [0, 1, 15, 30]],
			['two older ones a minute apart', [0, 15, 30, 31, 45]],
			['the same one twice', [0, 0, 15, 15, 30]],
			['3 missing and a few seconds off', [0, 60.1]],
		])('has a level with %s', async (_, minutes) => {
			expect((await give(minutes, 15)).water!.level).toBeCloseTo(8460, 6);
		});
	});

	test('drops a level from before one of 30 hours, while the readings are too few', async () => {
		const shadow = lakes.find(({ id }) => id === 'shadow-mountain')!;
		const back = noon + 30 * hour;
		// Falls 1 ft a day.
		const ask = (time: number) => {
			vi.setSystemTime(time * 1000);
			state = gives(stateBody, () =>
				readings({ now: time, age: 0 })
					.map(({ time }) => ({ time, feet: 8365 - (time - noon) / day }))
					.filter(({ time }) => time <= noon || time >= back),
			);
			return askOne(shadow);
		};
		const held = await ask(noon);
		expect(held.water!.level).toBeCloseTo(8365.036, 2);
		for (const hours of [5, 24, 45]) {
			expect(await ask(back + hours * hour), `${hours} h`).toEqual({
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(back + (hours + 1) * hour),
			});
		}

		const { water } = await ask(back + 2 * day);
		expect(water!.level).toBeCloseTo(8365 - 78 / 24 + 0.036, 2);
	});

	test('drops a level once the water is lower, while a slower pace gives too few', async () => {
		const shadow = lakes.find(({ id }) => id === 'shadow-mountain')!;
		const ask = (time: number) => {
			vi.setSystemTime(time * 1000);
			state = gives(stateBody, () =>
				readings({ now: time, age: 0 })
					.map(({ time }) => ({ time, feet: 8365 - (time - noon) / day }))
					.filter(({ time }) => time <= noon || (time - noon) % hour === 0),
			);
			return askOne(shadow);
		};
		// The last of its readings that are enough, and then a day on.
		expect(await ask(noon + 32 * hour)).not.toHaveProperty('error');

		expect(await ask(noon + 56 * hour)).not.toHaveProperty('water');
	});

	test('takes no level for Pinewood from readings older than its level may be', async () => {
		// Hourly during its fast fall, 5 of them span 4 hours.
		vi.setSystemTime(end * 1000);
		const hourly = fall.filter(({ time }) => time <= end - 5 * hour || (end - time) % hour === 0);
		state = gives(stateBody, () => [...flat, ...hourly]);

		expect(await askOne(pinewoodLake)).not.toHaveProperty('water');
	});

	describe.each([
		['pinewood', 5 * minute],
		['clear-creek', quarter],
		['lake-isabel', quarter],
		['pueblo', quarter],
		['shadow-mountain', quarter],
		['blue-mesa', hour],
		['navajo', hour],
	])('for %s', (id, spacing) => {
		const one = lakes.find((lake) => lake.id === id)!;
		const [source] = one.gauge.sources;
		const level = one.level_ft.min + 2;
		/** Three days of it, without the newest readings that are `missing`, by number. */
		function give(missing: (i: number) => boolean, now = noon) {
			vi.setSystemTime(now * 1000);
			const all = readings({
				now,
				age: 0,
				step: spacing,
				count: (3 * day) / spacing,
				rest: level - (source.zero_ft ?? 0),
			});
			const there = () => all.filter((_, i) => !missing(all.length - 1 - i));
			usgs = gives(usgsBody, there);
			state = gives(stateBody, there);
			usace = gives(usaceBody, there);
			return askOne(one);
		}

		test.each<[string, number[]]>([
			['none', []],
			['one', [3]],
			['two', [1, 2]],
			['two apart', [2, 6]],
			['three', [4, 5, 6]],
		])('has a level with %s missing of the newest', async (_, missing) => {
			const answer = await give((i) => missing.includes(i));

			expect(answer.water!.level).toBeCloseTo(level, 6);
			expect(answer).toMatchObject({ read_at: iso(noon), source: source.kind });
			expect(answer).not.toHaveProperty('error');
		});

		test('has one again at the 5th reading after a long gap', async () => {
			const since = (count: number) => (i: number) =>
				i >= count && i < count + 8 * (hour / spacing);
			expect(await give(since(4))).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });

			await env.DB.batch(['lakes', 'sources'].map((t) => env.DB.prepare(`DELETE FROM ${t}`)));
			expect((await give(since(5))).water!.level).toBeCloseTo(level, 6);
		});
	});
});

test('answers for a lake it has not seen before', async () => {
	await ask(lake);
	const answer = await ask(lake, { ...lake, id: 'new-lake' });

	expect(Object.keys(answer)).toEqual(['test-lake', 'new-lake']);
	expect(answer['new-lake']).toMatchObject({ water: { level: 4861.7, unit: 'ft' } });
});

describe('notices', () => {
	const settings = {
		NTFY_URL: 'https://ntfy.example',
		NTFY_TOPIC: 'made-up-topic',
		NTFY_TOKEN: 'example-token',
	};

	/** The answer for the first lake, once the notices have gone out too. */
	async function finish(lakes: Lake[] = [usgsLake], extra: object = settings) {
		const { body, attempts } = await levels({ ...env, ...extra }, lakes);
		await attempts;
		return body.lakes[lakes[0].id];
	}
	const messages = () => sent.map(({ body }) => body.message);

	describe('about a lake whose gauge reads from a zero of its own', () => {
		const withZero = (zero_ft: number): Lake => ({
			...lake,
			level_ft: { min: 8800, max: 8877 },
			gauge: { ...lake.gauge, sources: [{ kind: 'state', station: 'LOCAL', zero_ft }] },
		});
		const local = withZero(8831.2);
		const served = {
			water: { level: 8861.44, unit: 'ft' },
			read_at: iso(noon),
			source: 'state',
			use_until: iso(noon + 7 * day),
			refresh_after: iso(attempt(1)),
		};
		const stored = async () =>
			(
				await env.DB.prepare(
					'SELECT DISTINCT station, feet FROM readings ORDER BY station, feet',
				).all()
			).results;

		beforeEach(() => {
			state = gives(stateBody, () => feed([], 30.24));
		});

		test('serves and logs elevations', async () => {
			expect(await finish([local])).toEqual(served);
			expect(await stored()).toEqual([{ station: 'LOCAL/8831.2', feet: 8861.44 }]);
			expect(asked[0].searchParams.get('abbrev')).toBe('LOCAL');
		});

		test('holds the level while it stands, and no longer', async () => {
			await finish([local]);
			clock(attempt(1));
			state = gives(stateBody, () => feed([], 30.24).slice(-10));
			expect(await finish([local])).toMatchObject({
				water: served.water,
				error: 'READINGS_NOT_TRUSTED',
			});

			clock(attempt(1) + hour);
			// All that the level was taken from is there, and lower.
			state = gives(stateBody, () => feed([], 30.14).slice(-13));
			expect(await finish([local])).not.toHaveProperty('water');
		});

		test.each([
			[
				'a change of over 3 ft',
				'whose values failed the checks',
				() => feed(filled(20, 33.3), 30.24),
			],
			[
				'elevations, which it then adds its zero to',
				"outside the lake's range",
				() => feed([], 8861.44),
			],
		])('refuses %s, and names the station alone in the warning', async (_, what, make) => {
			state = gives(stateBody, make);

			expect(await finish([local])).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });
			expect(messages()).toEqual([`The state source (LOCAL) of test-lake gave readings ${what}.`]);
		});

		test('starts afresh when the zero is corrected', async () => {
			await finish([local]);
			const corrected = withZero(8830.7);
			vi.setSystemTime((noon + minute) * 1000);
			// Not the level of the old zero, even before the next attempt.
			expect(await finish([corrected])).not.toHaveProperty('water');

			clock(attempt(1));
			state = gives(stateBody, () => feed([], 30.24));
			expect(await finish([corrected])).toMatchObject({ water: { level: 8860.94, unit: 'ft' } });
			expect(await stored()).toEqual([
				{ station: 'LOCAL/8830.7', feet: 8860.94 },
				{ station: 'LOCAL/8831.2', feet: 8861.44 },
			]);
		});
	});

	describe.each([
		{ id: 'pinewood', station: 'PINRESCO', spacing: 5 * minute, min: 6556, max: 6581 },
		{ id: 'shadow-mountain', station: 'SHARESCO', spacing: quarter, min: 8333, max: 8369 },
	])('about $id, when its gauge reads outside its range', ({ id, station, spacing, min, max }) => {
		const one = lakes.find((lake) => lake.id === id)!;
		const low = min - 0.35;
		const usual = min + 1;
		const outside = `The state source (${station}) of ${id} gave readings outside the lake's range.`;
		const refused = (time: number) => ({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(time + hour),
		});

		/** Asks at a time, when the gauge has given 3 days of readings up to then. */
		function askAt(time: number, feet: (time: number) => number) {
			vi.setSystemTime(time * 1000);
			state = gives(stateBody, () =>
				readings({ now: time, age: 0, step: spacing, count: (3 * day) / spacing }).map(
					({ time }) => ({ time, feet: feet(time) }),
				),
			);
			return finish([one]);
		}
		const newest = (...feet: number[]) =>
			askAt(noon, (time) => feet[(noon - time) / spacing] ?? usual);
		/** Falls through the lowest level at 14:00, and sits flat under it from 14:42. */
		const falls = (time: number) => Math.max(low, usual - (0.5 * Math.max(0, time - noon)) / hour);
		const forget = () =>
			env.DB.batch(['lakes', 'sources'].map((table) => env.DB.prepare(`DELETE FROM ${table}`)));

		test('has no level while it sits flat under it', async () => {
			expect(await askAt(noon, () => low)).toEqual(refused(noon));
			expect(messages()).toEqual([outside]);
		});

		test('takes no level from before a fall', async () => {
			const time = noon + 5 * hour;

			expect(await askAt(time, falls)).toEqual(refused(time));
			expect(messages()).toEqual([outside]);
		});

		test('drops the level it had before the fall', async () => {
			const before = noon + 1.75 * hour;
			expect(await askAt(before, falls)).toMatchObject({ read_at: iso(before) });
			expect(sent).toEqual([]);

			// Each is within the life of that level.
			for (const time of [before + 2 * hour, before + 3 * hour]) {
				expect(await askAt(time, falls)).toEqual(refused(time));
			}
		});

		test('has a level again once 5 of the newest 8 are back in range', async () => {
			const back = noon + 6 * hour;
			const returns = (time: number) => (time <= noon ? usual : time < back ? low : min + 0.1);
			const fourth = back + 3 * spacing;
			expect(await askAt(fourth, returns)).toEqual(refused(fourth));

			await forget();
			const { water, read_at } = await askAt(fourth + spacing, returns);
			expect(water!.level).toBeCloseTo(min + 0.1, 6);
			expect(read_at).toBe(iso(fourth + spacing));
		});

		test('needs 2 days in range after a day out of it', async () => {
			const back = noon + 25 * hour;
			const returns = (time: number) => (time <= noon || time >= back ? usual : low);
			const early = back + 2 * day - 3 * spacing;
			expect(await askAt(early, returns)).toEqual(refused(early));

			await forget();
			expect(await askAt(back + 2 * day, returns)).toMatchObject({ water: { level: usual } });
		});

		test.each([
			['the newest is 0', [0]],
			['the 4th newest is 0', [usual, usual, usual, 0]],
			['3 of the newest 8 are bad', [0, usual, max + 1, usual, usual, 0]],
		])('still has a level when %s', async (_, feet) => {
			const answer = await newest(...feet);

			expect(answer).toMatchObject({ water: { level: usual } });
			expect(answer).not.toHaveProperty('error');
			expect(sent).toEqual([]);
		});

		test('has no level while it reads over the top', async () => {
			const rises = (time: number) => (time <= noon ? max - 0.5 : max + 0.5);
			expect(await askAt(noon, rises)).toMatchObject({ water: { level: max - 0.5 } });

			const time = noon + 2 * hour;
			expect(await askAt(time, rises)).toEqual(refused(time));
			expect(messages()).toEqual([outside]);
		});
	});

	test.each([1, 3, 7])('keeps the level of one source when the other gives %i zeros', async (n) => {
		await finish([lake]);
		clock(noon + 2 * hour);
		usgs = down;
		state = gives(stateBody, () => feed(filled(n, 0)).slice(-n));

		expect(await finish([lake])).toEqual({
			...trusted,
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(noon + 3 * hour),
		});
	});

	// Both measure the same water, so 8 are as good as the first one's own.
	test.each([8, 288])(
		'drops the level of one source when the other gives %i readings under the range',
		async (n) => {
			await finish([lake]);
			clock(noon + 2 * hour);
			usgs = down;
			state = gives(stateBody, () => feed(filled(n, 4751)).slice(-n));

			expect(await finish([lake])).not.toHaveProperty('water');
		},
	);

	test.each([1, 7])('drops the level of a source that now gives only %i zeros', async (n) => {
		await finish();
		clock(noon + 2 * hour);
		usgs = gives(usgsBody, () => feed(filled(n, 0)).slice(-n));

		// It no longer has the readings of the level.
		expect(await finish()).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(noon + 3 * hour),
		});
		expect(sent).toEqual([]);
	});

	test('keeps the level of one source when the other read under the range before it', async () => {
		await finish([lake]);
		clock(noon + 2 * hour, filled(20, 4751));
		usgs = down;
		state = gives(stateBody, () => feed(filled(20, 4751)).filter(({ time }) => time < noon));

		expect(await finish([lake])).toMatchObject({ water: trusted.water, read_at: iso(noon) });
	});

	describe('about Blue Mesa, whose gauge is hourly and whose level is good for a day', () => {
		const blueMesa = lakes.find(({ id }) => id === 'blue-mesa')!;
		const hourly = (newest: number[] = []) =>
			gives(stateBody, () =>
				readings({ now: noon, age: 0, step: hour, count: 72, rest: 7430.5, newest }),
			);

		test('serves a level for 24 hours and asks again when the next reading is due', async () => {
			state = hourly();

			expect(await finish([blueMesa])).toEqual({
				water: { level: 7430.5, unit: 'ft' },
				read_at: iso(noon),
				source: 'state',
				use_until: iso(noon + day),
				refresh_after: iso(noon + hour + minute),
			});
			expect(asked[0].searchParams.get('abbrev')).toBe('BLMRESCO');
		});

		test('takes a change of up to 4 ft', async () => {
			state = hourly(filled(8, 7434.4));
			expect(await finish([blueMesa])).toMatchObject({ water: { level: 7434.4, unit: 'ft' } });

			await env.DB.prepare('DELETE FROM lakes').run();
			state = hourly(filled(8, 7434.6));
			expect(await finish([blueMesa])).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });
		});

		test('sends the critical notice at the attempt that finds the level expired', async () => {
			state = hourly();
			await finish([blueMesa]);
			state = down;
			const seen = [];
			for (let time = noon + minute; time <= noon + 2 * day + hour; time += minute) {
				vi.setSystemTime(time * 1000);
				const before = sent.length;
				const { water } = await finish([blueMesa]);
				if (sent.slice(before).some(({ body }) => body.priority === 5)) {
					seen.push({ time: iso(time), served: water !== undefined });
				}
				if (time === noon + day) expect(water).toBeDefined();
			}

			expect(seen).toEqual([
				{ time: iso(noon + day + minute), served: false },
				{ time: iso(noon + 2 * day + minute), served: false },
			]);
		});
	});

	describe('about Navajo, whose gauge is hourly and of the Corps of Engineers', () => {
		const navajoLake = lakes.find(({ id }) => id === 'navajo')!;
		const hourly = (newest: number[] = []) =>
			readings({ now: noon, age: 0, step: hour, count: 72, rest: 6076.6, newest });
		const served = {
			water: { level: 6076.6, unit: 'ft' },
			read_at: iso(noon),
			source: 'usace',
			use_until: iso(noon + day),
		};

		beforeEach(() => {
			usace = gives(usaceBody, hourly);
		});

		test('serves a level for 24 hours and asks again when the next reading is due', async () => {
			const timeout = vi.spyOn(AbortSignal, 'timeout');

			expect(await finish([navajoLake])).toEqual({
				...served,
				refresh_after: iso(noon + hour + minute),
			});
			expect(timeout.mock.calls).toEqual([[7000]]);
			expect(asked[0].searchParams.get('begin')).toBe('2027-05-29T12:00:00.000Z');
			expect(sent).toEqual([]);

			vi.setSystemTime((noon + hour + minute - 1) * 1000);
			await finish([navajoLake]);
			expect(asked).toHaveLength(1);
			vi.setSystemTime((noon + hour + minute) * 1000);
			await finish([navajoLake]);
			expect(asked).toHaveLength(2);
		});

		test('serves no level the Corps has emptied, and warns of nothing', async () => {
			usace = gives(usaceBody, () => hourly().map((reading) => ({ ...reading, feet: 6079 })));
			await finish([navajoLake]);
			// All 3 ft high, and now without a value. Only the newest hour has one.
			vi.setSystemTime((noon + hour + minute) * 1000);
			usace = () =>
				Response.json({
					units: 'ft',
					values: [
						...hourly().map(({ time }) => [time * 1000, null, 5]),
						[(noon + hour) * 1000, 6076, 3],
					],
				});

			expect(await finish([navajoLake])).toEqual({
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(noon + 2 * hour + minute),
			});
			expect(sent).toEqual([]);
		});

		test('serves no level of readings withdrawn, when the rest are corrected', async () => {
			usace = gives(usaceBody, () => hourly(filled(72, 6080)));
			await finish([navajoLake]);
			vi.setSystemTime((noon + hour + minute) * 1000);
			usace = gives(usaceBody, () => hourly().slice(-4));

			expect(await finish([navajoLake])).toEqual({
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(noon + 2 * hour + minute),
			});
		});

		test('asks again within an hour once a gauge 15 hours behind has caught up', async () => {
			const upTo = (last: number) => () =>
				readings({ now: last, age: 0, step: hour, count: 72, rest: 6076.6 });
			usace = gives(usaceBody, upTo(noon - 15 * hour));
			await finish([navajoLake]);
			vi.setSystemTime((noon + quarter) * 1000);
			usace = gives(usaceBody, upTo(noon - 14 * hour));
			await finish([navajoLake]);
			const caughtUp = noon + 76 * minute;
			vi.setSystemTime(caughtUp * 1000);
			usace = gives(usaceBody, upTo(noon + hour));

			expect(await finish([navajoLake])).toMatchObject({
				read_at: iso(noon + hour),
				refresh_after: iso(caughtUp + hour + minute),
			});
		});

		test('names the format it reads, which the service refuses to answer without', async () => {
			usgs = down;
			await finish([lake]);
			await finish([navajoLake]);

			const agent = { 'User-Agent': 'lakes-levels (+https://github.com/Rogue-Tinkerer-LLC/lakes)' };
			expect(hosts().slice(0, 2)).toEqual(['usgs', 'state']);
			expect(askedWith).toEqual([agent, agent, { ...agent, Accept: 'application/json;version=2' }]);
		});

		test('takes the same station of another office for another gauge', async () => {
			await finish([navajoLake]);
			const [source] = navajoLake.gauge.sources;
			const sources = [{ ...source, office: 'SPK' }];
			const moved = { ...navajoLake, gauge: { ...navajoLake.gauge, sources } };
			vi.setSystemTime((noon + 5 * hour + minute) * 1000);
			usace = gives(usaceBody, () =>
				readings({ now: noon + 5 * hour, age: 0, step: hour, count: 6, rest: 6078 }),
			);

			// Its readings are too few, and neither the others nor their level are its own.
			expect(await finish([moved])).toEqual({
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(noon + 6 * hour + minute),
			});
		});

		test('logs the readings under the source, its office, and its station', async () => {
			await finish([navajoLake]);

			const { results } = await env.DB.prepare(
				'SELECT source, station, count(*) AS n FROM readings GROUP BY source, station',
			).all();
			expect(results).toEqual([
				{ source: 'usace', station: 'SPA/Navajo.Elev.Inst.1Hour.0.DCP-rev', n: 72 },
			]);
		});

		test('serves a real answer as it is, with no datum offset', async () => {
			// When it was given. Its newest reading was from 21:00.
			const now = at('2026-12-31T22:46:04Z');
			vi.setSystemTime(now * 1000);
			usace = () => Response.json(navajo);

			expect(await finish([navajoLake])).toEqual({
				water: { level: 6076.61, unit: 'ft' },
				read_at: '2026-12-31T21:00:00Z',
				source: 'usace',
				use_until: '2027-01-01T21:00:00Z',
				refresh_after: iso(now + quarter),
			});
		});

		test('does not count the hours that have no value', async () => {
			// From 10 hours ago back, among the 72 it gives.
			const without = (count: number) => () => {
				const empty = ({ time }: Reading) =>
					time <= noon - 10 * hour && time > noon - (10 + count) * hour;
				const values = hourly().map((reading) =>
					empty(reading) ? [reading.time * 1000, null, 5] : [reading.time * 1000, reading.feet, 3],
				);
				return Response.json({ units: 'ft', values });
			};
			usace = without(24);
			expect(await finish([navajoLake])).toMatchObject(served);

			await env.DB.batch(['readings', 'lakes'].map((t) => env.DB.prepare(`DELETE FROM ${t}`)));
			usace = without(25);
			expect(await finish([navajoLake])).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });
			// Too few readings is silence. Counted, the empty hours would be bad values, and a warning.
			expect(sent).toEqual([]);
		});

		test('takes a change of up to 4 ft', async () => {
			usace = gives(usaceBody, () => hourly(filled(8, 6080.5)));
			expect(await finish([navajoLake])).toMatchObject({ water: { level: 6080.5, unit: 'ft' } });

			await env.DB.prepare('DELETE FROM lakes').run();
			usace = gives(usaceBody, () => hourly(filled(8, 6080.7)));
			expect(await finish([navajoLake])).toEqual({
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(noon + hour),
			});
			expect(messages()).toEqual([
				'The usace source (Navajo.Elev.Inst.1Hour.0.DCP-rev) of navajo ' +
					'gave readings whose values failed the checks.',
			]);
		});

		const unreadable = 'answered with nothing that can be read as readings';
		const values = [[noon * 1000, 6076.6, 3]];
		// The bodies of the 404 and the 400 are what the service gives.
		test.each<[string, string, Answer]>([
			['the units are wrong', unreadable, () => Response.json({ units: 'm', values })],
			['there are no values', unreadable, () => Response.json({ units: 'ft' })],
			['it is not JSON', unreadable, () => new Response('<html>')],
			[
				'the series is unknown',
				'answered with HTTP status 404',
				() => Response.json({ message: 'Not found.', details: {} }, { status: 404 }),
			],
			[
				'the office is unknown',
				'answered with HTTP status 400',
				() => Response.json({ message: 'Bad Request.', details: {} }, { status: 400 }),
			],
			[
				'the service fails',
				'answered with HTTP status 500',
				() => new Response('', { status: 500 }),
			],
			[
				'it takes too long',
				'took too long to answer',
				() => Promise.reject(new DOMException('too slow', 'TimeoutError')),
			],
		])('warns and rests an hour when %s', async (_, what, answer) => {
			usace = answer;
			const failed = { error: 'UPSTREAM_UNAVAILABLE', try_again_after: iso(noon + hour) };

			expect(await finish([navajoLake])).toEqual(failed);
			vi.setSystemTime((noon + hour - 1) * 1000);
			expect(await finish([navajoLake])).toEqual(failed);
			expect(asked).toHaveLength(1);
			expect(messages()).toEqual([
				`The usace source (Navajo.Elev.Inst.1Hour.0.DCP-rev) of navajo ${what}.`,
			]);

			vi.setSystemTime((noon + hour) * 1000);
			usace = gives(usaceBody, hourly);
			expect(await finish([navajoLake])).toMatchObject(served);
		});
	});

	const warning = {
		topic: 'made-up-topic',
		title: 'Gauge trouble at test-lake',
		message: 'The usgs source (USGS-07099350) of test-lake answered with HTTP status 503.',
		priority: 3,
		tags: ['warning'],
	};

	test('sends one warning when a source fails', async () => {
		usgs = down;
		await finish();

		expect(sent).toEqual([
			{
				url: 'https://ntfy.example',
				method: 'POST',
				headers: { Authorization: 'Bearer example-token' },
				// The token must not follow one.
				redirect: 'manual',
				body: warning,
			},
		]);
	});

	test.each([undefined, ''])('sends no authorization when the token is %j', async (NTFY_TOKEN) => {
		usgs = down;
		await finish([usgsLake], { ...settings, NTFY_TOKEN });

		expect(sent).toMatchObject([{ headers: {}, body: warning }]);
		expect(sent[0].headers).not.toHaveProperty('Authorization');
	});

	test.each([
		{ NTFY_URL: undefined },
		{ NTFY_URL: '' },
		{ NTFY_TOPIC: undefined },
		{ NTFY_TOPIC: '' },
	])('sends nothing with %j', async (missing) => {
		await finish();
		clock(noon + 2 * day);
		usgs = down;
		await finish([usgsLake], { ...settings, ...missing });

		expect(asked).toHaveLength(2);
		expect(sent).toEqual([]);
	});

	const timedOut = () => Promise.reject(new DOMException('too slow', 'TimeoutError'));
	test.each<[string, Answer]>([
		['gave no answer', () => Promise.reject(new TypeError('offline'))],
		['took too long to answer', timedOut],
		['answered with HTTP status 403', () => new Response('', { status: 403 })],
		['answered with HTTP status 429', () => new Response('', { status: 429 })],
		['answered with nothing that can be read as readings', () => new Response('<html>')],
		[
			'gave readings whose values failed the checks',
			gives(usgsBody, () => feed(filled(20, 4766.9))),
		],
		["gave readings outside the lake's range", gives(usgsBody, () => feed([], -999999))],
	])('says that a source %s', async (what, answer) => {
		usgs = answer;
		await finish();

		expect(messages()).toEqual([`The usgs source (USGS-07099350) of test-lake ${what}.`]);
	});

	test.each<[string, Answer]>([
		['too few', gives(usgsBody, () => feed().slice(-100))],
		['too old', gives(usgsBody, () => feed().slice(0, -90))],
	])('sends no warning when the readings are %s', async (_, answer) => {
		usgs = answer;

		expect(await finish()).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });
		expect(sent).toEqual([]);
	});

	test('sends one warning for each source that fails', async () => {
		usgs = state = down;
		await finish([lake]);

		expect(messages()).toEqual([
			warning.message,
			'The state source (PUERESCO) of test-lake answered with HTTP status 503.',
		]);
	});

	test('sends nothing for a good answer, a late reading, or a source at rest', async () => {
		await finish([lake]);
		clock(attempt(1));
		usgs = gives(usgsBody, () => feed().filter(({ time }) => time <= noon));
		await finish([lake]);
		expect(asked).toHaveLength(2);
		expect(sent).toEqual([]);

		clock(attempt(1) + quarter);
		usgs = down;
		await finish([lake]);
		expect(sent).toHaveLength(1);
		clock(attempt(1) + 2 * quarter + minute);
		asked = [];
		await finish([lake]);
		expect(hosts()).toEqual(['state']);
		expect(sent).toHaveLength(1);
	});

	test('warns of the source even when our database fails right after', async () => {
		usgs = down;
		await finish([usgsLake], { ...failing(/INSERT INTO sources/), ...settings });

		expect(messages()).toEqual([warning.message]);
	});

	test('sends no warning for an error of our own database', async () => {
		await finish([usgsLake], { ...failing(/INSERT INTO readings/), ...settings });

		expect(sent).toEqual([]);
	});

	test('puts no key, token, or address in a message', async () => {
		await finish([lake]);
		clock(noon + 2 * day);
		usgs = state = () => Promise.reject(new TypeError('https://gauge.example/?key=usgs-secret'));
		await finish([lake], { ...settings, USGS_API_KEY: 'usgs-secret', DWR_API_KEY: 'dwr-secret' });

		expect(sent.length).toBeGreaterThanOrEqual(2);
		for (const { body } of sent) {
			expect(JSON.stringify(body)).not.toMatch(/secret|example-token|https?:/);
		}
	});

	const hangs = (signal: AbortSignal) =>
		new Promise<Response>((_, reject) =>
			signal.addEventListener('abort', () => reject(signal.reason)),
		);
	test.each<[string, typeof ntfy]>([
		['refuses', () => new Response('', { status: 500 })],
		['redirects', () => new Response(null, { status: 302 })],
		['cannot be reached', () => Promise.reject(new TypeError('offline'))],
		['never answers', hangs],
	])('gives the same answer when the server %s', async (_, answer) => {
		usgs = down;
		ntfy = answer;
		const stop = new AbortController();
		const timeout = vi.spyOn(AbortSignal, 'timeout').mockReturnValue(stop.signal);
		// Comes while the server still has the notice.
		const { body, maxAge, attempts } = await levels({ ...env, ...settings }, [usgsLake]);

		expect(body.lakes['test-lake']).toEqual({
			error: 'UPSTREAM_UNAVAILABLE',
			try_again_after: iso(noon + hour),
		});
		expect(maxAge).toBe(hour);
		while (sent.length === 0) await new Promise((resolve) => setTimeout(resolve, 1));
		expect(timeout.mock.calls).toEqual([[7000], [5000]]);
		stop.abort();
		await attempts;
	});

	describe('when the log has nothing from the last 24 hours', () => {
		const critical = {
			topic: 'made-up-topic',
			title: 'No data for test-lake in 24 hours',
			message:
				'The newest reading of test-lake is from 2027-06-01T12:00:00Z. ' +
				'The address or the format of its gauges may have changed.',
			priority: 5,
			tags: ['rotating_light'],
		};
		const criticals = () => sent.map(({ body }) => body).filter(({ priority }) => priority === 5);
		const old = noon + 21 * day;
		/** Answers, but with nothing from the last 30 hours. */
		const stale = gives(usgsBody, () => feed().slice(0, -120));

		/** Nobody has called for three weeks. */
		async function idle(lakes?: Lake[]) {
			await finish(lakes);
			clock(old);
			asked = [];
		}

		test('sends no notice when the attempt finds current readings', async () => {
			await idle();

			expect(await finish()).toMatchObject({
				...trusted,
				read_at: iso(old),
				use_until: iso(old + 7 * day),
			});
			expect(asked).toHaveLength(1);
			expect(sent).toEqual([]);
		});

		test('sends one when the attempt fails', async () => {
			await idle();
			usgs = down;
			await finish();

			expect(sent.map(({ body }) => body)).toEqual([warning, critical]);
			expect(sent[1].headers).toEqual({ Authorization: 'Bearer example-token' });
		});

		test('sends one when the attempt finds only older readings', async () => {
			await idle();
			usgs = stale;
			await finish();

			const message = critical.message.replace(iso(noon), iso(old - 30 * hour));
			expect(criticals()).toEqual([{ ...critical, message }]);
		});

		test('sends none when any of the sources has a newer one', async () => {
			await idle([lake]);
			usgs = down;
			await finish([lake]);

			expect(sent.map(({ body }) => body)).toEqual([warning]);
		});

		test('does not count a reading dated in the future', async () => {
			await idle();
			usgs = gives(usgsBody, () => [{ time: old + hour, feet: 4861.7 }]);
			await finish();

			expect(criticals()).toEqual([critical]);
		});

		test('does not count one either once its time has come', async () => {
			const times: number[] = [];
			for (let i = 0; i <= 73; i++) {
				clock(noon + i * hour);
				const ahead = { time: noon + 2 * day, feet: 4861.7 };
				usgs = i === 0 ? gives(usgsBody, () => [...feed(), ahead]) : down;
				const before = criticals().length;
				await finish();
				if (criticals().length > before) times.push(i);
			}

			expect(times).toEqual([25, 49, 73]);
		});

		test('sends none for a lake that never had a reading', async () => {
			usgs = down;
			await finish();

			expect(sent.map(({ body }) => body)).toEqual([warning]);
		});

		/** The hours, of the first 80 with a gauge that fails, in which one was sent, and the warnings. */
		async function hours(at50: Answer) {
			const times: number[] = [];
			for (let i = 0; i <= 80; i++) {
				clock(noon + i * hour);
				if (i > 0) usgs = i === 50 ? at50 : down;
				const before = criticals().length;
				await finish();
				if (criticals().length > before) times.push(i);
			}
			return { times, warnings: sent.length - criticals().length };
		}

		test('sends one every 24 hours, and at once when data came back and stopped again', async () => {
			// Every failure has its warning all the while.
			expect(await hours(gives(usgsBody, () => feed()))).toEqual({
				times: [25, 49, 75],
				warnings: 79,
			});
		});

		test('waits out the 24 hours when what came back was itself 23 hours old', async () => {
			const { times } = await hours(gives(usgsBody, () => feed().slice(0, -23 * 4)));

			expect(times).toEqual([25, 49, 73]);
		});

		test('sends one every 24 hours for a feed that moves, but runs a day behind', async () => {
			const times: number[] = [];
			for (let i = 0; i <= 48; i++) {
				clock(noon + i * hour);
				usgs = gives(usgsBody, () => feed().slice(0, -97));
				const before = criticals().length;
				await finish();
				if (criticals().length > before) times.push(i);
			}

			expect(times).toEqual([0, 24, 48]);
		});

		test.each<[string, typeof ntfy]>([
			['refuses it', () => new Response('', { status: 500 })],
			['cannot be reached', () => Promise.reject(new TypeError('offline'))],
		])('tries again at the next attempt when the server %s', async (_, answer) => {
			await idle();
			for (const i of [0, 1, 2]) {
				clock(old + i * hour);
				usgs = down;
				ntfy = i === 0 ? answer : () => new Response('{}');
				await finish();
			}

			expect(criticals()).toHaveLength(2);
		});

		test('sends one of each for many requests at once', async () => {
			await idle();
			usgs = down;
			await Promise.all(Array.from({ length: 10 }, () => finish()));

			expect(sent.map(({ body }) => body)).toEqual([warning, critical]);
		});

		test('leaves it to the request that is asking', async () => {
			await idle();
			let release!: (response: Response) => void;
			usgs = () => new Promise((resolve) => (release = resolve));
			const first = finish();
			while (asked.length === 0) await new Promise((resolve) => setTimeout(resolve, 1));
			await finish();
			expect(sent).toEqual([]);

			release(new Response(usgsBody(feed())));
			await first;
			expect(sent).toEqual([]);
		});

		test('sends none when every source is at rest', async () => {
			await idle();
			await env.DB.prepare('UPDATE sources SET failed_at = ?')
				.bind(old - minute)
				.run();

			expect(await finish()).toMatchObject({ error: 'UPSTREAM_UNAVAILABLE' });
			expect(asked).toEqual([]);
			expect(sent).toEqual([]);
		});

		test.each([
			/INSERT INTO lakes/,
			/SELECT source/,
			/INSERT INTO readings/,
			/INSERT INTO sources/,
			/SELECT read_at/,
			/UPDATE lakes/,
			/^SELECT max/,
		])('sends none when our database fails at %s', async (statement) => {
			await idle();
			await finish([usgsLake], { ...failing(statement), ...settings });

			expect(sent).toEqual([]);
		});

		test.each<[string, Answer, number]>([
			['current readings', (since) => gives(usgsBody, () => feed())(since), 0],
			['a failure', down, 1],
		])(
			'decides after the attempt, when that ends past 8 seconds with %s',
			async (_, end, count) => {
				await idle();
				let release!: () => void;
				const released = new Promise<void>((resolve) => (release = resolve));
				usgs = (since) => released.then(() => end(since));
				const realTimeout = setTimeout;
				vi.useFakeTimers({ toFake: ['Date', 'setTimeout', 'clearTimeout'] });
				vi.setSystemTime(old * 1000);
				const coming = levels({ ...env, ...settings }, [usgsLake]);
				while (asked.length === 0) await new Promise((resolve) => realTimeout(resolve, 1));
				vi.advanceTimersByTime(8000);
				const { body, attempts } = await coming;

				expect(body.lakes['test-lake']).toEqual({ refresh_after: iso(old + minute) });
				expect(sent).toEqual([]);
				release();
				await attempts;
				expect(criticals()).toHaveLength(count);
			},
		);
	});
});

describe('the endpoint', () => {
	const incoming = (path: string, method = 'GET') =>
		new Request<unknown, IncomingRequestCfProperties>(`https://lakes.roguetinkerer.com${path}`, {
			method,
		});

	async function request(path = '/v1/levels', method?: string, extra = {}) {
		const ctx = createExecutionContext();
		const response = await worker.fetch(incoming(path, method), { ...env, ...extra }, ctx);
		await waitOnExecutionContext(ctx);
		return response;
	}

	beforeEach(() => {
		usgs = gives(usgsBody, () => feed([], 4862.13));
		state = gives(stateBody, () => feed([], 8366.02));
		usace = gives(usaceBody, () => feed([], 6076.61));
	});

	/** Matches an answer for every bundled lake, with these for the ones given. */
	const withEvery = (known: Record<string, unknown>) => ({
		...Object.fromEntries(lakes.map(({ id }) => [id, expect.any(Object)])),
		...known,
	});

	test('answers for every lake in one shape', async () => {
		const response = await request();

		expect(response.status).toBe(200);
		expect(Object.fromEntries(response.headers)).toEqual({
			'content-type': 'application/json',
			'cache-control': 'public, max-age=960',
		});
		expect(await response.json()).toEqual({
			now: '2027-06-01T12:00:00Z',
			lakes: withEvery({
				pueblo: {
					water: { level: 4862.13, unit: 'ft' },
					read_at: '2027-06-01T12:00:00Z',
					source: 'usgs',
					use_until: '2027-06-08T12:00:00Z',
					refresh_after: '2027-06-01T12:16:00Z',
				},
				'shadow-mountain': {
					water: { level: 8366.02, unit: 'ft' },
					read_at: '2027-06-01T12:00:00Z',
					source: 'state',
					use_until: '2027-06-08T12:00:00Z',
					refresh_after: '2027-06-01T12:16:00Z',
				},
			}),
		});
	});

	test('answers 200 with the trouble per lake', async () => {
		await request();
		vi.setSystemTime(attempt(1) * 1000);
		state = down;
		const response = await request();

		expect(response.status).toBe(200);
		expect(await response.json()).toEqual({
			now: '2027-06-01T12:16:00Z',
			lakes: withEvery({
				pueblo: {
					water: { level: 4862.13, unit: 'ft' },
					read_at: '2027-06-01T12:15:00Z',
					source: 'usgs',
					use_until: '2027-06-08T12:15:00Z',
					refresh_after: '2027-06-01T12:32:00Z',
				},
				'shadow-mountain': {
					water: { level: 8366.02, unit: 'ft' },
					read_at: '2027-06-01T12:00:00Z',
					source: 'state',
					use_until: '2027-06-08T12:00:00Z',
					error: 'UPSTREAM_UNAVAILABLE',
					try_again_after: '2027-06-01T13:16:00Z',
				},
			}),
		});
		expect(response.headers.get('Cache-Control')).toBe('public, max-age=960');
	});

	test.each([
		[500, 460],
		[950, 60],
	])('after %i seconds lets the answer be kept for %i', async (after, maxAge) => {
		await request();
		vi.setSystemTime((noon + after) * 1000);

		const { headers } = await request();
		expect(headers.get('Cache-Control')).toBe(`public, max-age=${maxAge}`);
	});

	test.each([600, 59, 10, 1, 0])(
		'lets nobody keep a level that ends in %i s for longer',
		async (left) => {
			await request();
			vi.setSystemTime((noon + 7 * day - left) * 1000);
			usgs = state = usace = down;

			const response = await request();
			expect(await response.json()).toMatchObject({
				lakes: { pueblo: { use_until: '2027-06-08T12:00:00Z' } },
			});
			expect(response.headers.get('Cache-Control')).toBe(`public, max-age=${left}`);
		},
	);

	test('never shows a key', async () => {
		usgs = down;
		const keys = { USGS_API_KEY: 'usgs-secret', DWR_API_KEY: 'dwr-secret' };

		expect(await (await request('/v1/levels', 'GET', keys)).text()).not.toContain('secret');
	});

	test('knows no other path', async () => {
		for (const path of ['/', '/v1', '/v1/levels/', '/v1/levels/pueblo', '/v2/levels']) {
			expect((await request(path)).status, path).toBe(404);
		}
		expect(asked).toEqual([]);
	});

	test('takes no other method', async () => {
		for (const method of ['POST', 'PUT', 'DELETE', 'HEAD', 'OPTIONS']) {
			const response = await request('/v1/levels', method);
			expect(response.status, method).toBe(405);
			expect(response.headers.get('Allow')).toBe('GET');
		}
		expect(asked).toEqual([]);
	});

	test('answers 503, to be kept by nobody, when the whole database is down', async () => {
		const prepare = () => {
			throw new Error('D1_ERROR: overloaded');
		};
		const ctx = createExecutionContext();
		const waitUntil = vi.spyOn(ctx, 'waitUntil');
		const response = await worker.fetch(
			incoming('/v1/levels'),
			{ ...env, DB: { prepare } as unknown as D1Database },
			ctx,
		);
		await waitUntil.mock.calls[0][0];

		expect(response.status).toBe(503);
		expect(Object.fromEntries(response.headers)).toEqual({ 'cache-control': 'no-store' });
		expect(await response.text()).toBe('');
	});

	test('answers 503 when it cannot read the lakes it does not ask about', async () => {
		await request();
		await env.DB.prepare("UPDATE lakes SET next_at = ? WHERE lake = 'pueblo'").bind(noon).run();

		expect((await request('/v1/levels', 'GET', failing(/SELECT \* FROM lakes/))).status).toBe(503);
	});

	test.each([/INSERT INTO lakes/, /INSERT INTO readings/, /UPDATE lakes/])(
		'answers 200 with every level it can read when %s fails',
		async (statement) => {
			await request();
			vi.setSystemTime(attempt(1) * 1000);
			const response = await request('/v1/levels', 'GET', failing(statement));

			expect(response.status).toBe(200);
			expect(response.headers.get('Cache-Control')).toBe('no-store');
			expect(await response.json()).toMatchObject({
				lakes: { pueblo: { water: { level: 4862.13 }, error: 'INTERNAL_ERROR' } },
			});
		},
	);

	describe('when something takes too long', () => {
		const soon = { refresh_after: iso(attempt(1) + minute) };
		const broken = {
			error: 'INTERNAL_ERROR',
			try_again_after: iso(attempt(1) + 8 + minute),
		};

		/**
		 * The answer at the time limit, when every statement and address that matches hangs until
		 * `finish`. `ready` sets the clock and the gauges for it.
		 */
		async function lateAnswer(slow: RegExp, ready: () => void) {
			const realTimeout = setTimeout;
			vi.useFakeTimers({ toFake: ['Date', 'setTimeout', 'clearTimeout'] });
			ready();
			let reached = false;
			let release!: () => void;
			const released = new Promise<void>((resolve) => (release = resolve));
			const pass = async (text: string) => {
				if (!slow.test(text)) return;
				reached = true;
				await released;
			};
			const wrap = (sql: string, statement: D1PreparedStatement): D1PreparedStatement =>
				({
					bind: (...values: unknown[]) => wrap(sql, statement.bind(...values)),
					all: () => pass(sql).then(() => statement.all()),
					run: () => pass(sql).then(() => statement.run()),
				}) as D1PreparedStatement;
			const DB = { prepare: (sql: string) => wrap(sql, env.DB.prepare(sql)) } as D1Database;
			const { fetch } = globalThis;
			vi.stubGlobal('fetch', (url: string, init: RequestInit) =>
				pass(url).then(() => fetch(url, init)),
			);

			const ctx = createExecutionContext();
			const waitUntil = vi.spyOn(ctx, 'waitUntil');
			const answered = vi.fn();
			const coming = worker.fetch(incoming('/v1/levels'), { ...env, DB }, ctx);
			void coming.then(answered);
			const pause = () => new Promise((resolve) => realTimeout(resolve, 20));
			while (!reached) await pause();
			vi.advanceTimersByTime(7999);
			await pause();
			expect(answered).not.toHaveBeenCalled();
			vi.advanceTimersByTime(1);
			const response = await coming;

			const finish = async () => {
				release();
				await waitUntil.mock.calls[0][0];
			};
			return { response, finish };
		}

		test.each<[string, RegExp, object, string]>([
			['the claim', /INSERT INTO lakes/, { ...trusted, ...broken }, 'no-store'],
			['a gauge', /^https/, { ...trusted, ...soon }, 'public, max-age=60'],
			['the log write', /INSERT INTO readings/, { ...trusted, ...soon }, 'public, max-age=60'],
			['the end of the attempt', /UPDATE lakes/, { ...trusted, ...soon }, 'public, max-age=60'],
		])('answers after 8 seconds of %s, and lets it finish', async (_, slow, answer, keep) => {
			clock(noon);
			await request();

			const { response, finish } = await lateAnswer(slow, () => clock(attempt(1)));

			expect(response.headers.get('Cache-Control')).toBe(keep);
			const { lakes: answers } = await response.json<{ lakes: Record<string, object> }>();
			expect(answers.pueblo).toEqual(answer);

			await finish();
			const row = "SELECT read_at FROM lakes WHERE lake = 'pueblo' AND settled_at IS NOT NULL";
			expect(await env.DB.prepare(row).first('read_at')).toBe(noon + quarter);
		});

		test('answers 503 after 8 seconds of every read', async () => {
			await request();
			vi.setSystemTime((attempt(1) - minute) * 1000);

			const { response, finish } = await lateAnswer(/SELECT \* FROM lakes/, () => {});
			expect(response.status).toBe(503);
			expect(response.headers.get('Cache-Control')).toBe('no-store');
			await finish();
		});

		test('does not give a level it has dropped since the attempt began', async () => {
			await request();

			const { response, finish } = await lateAnswer(/SET settled_at = \?/, () => {
				vi.setSystemTime(attempt(1) * 1000);
				state = gives(stateBody, () => feed([], 8300));
			});
			const level = "SELECT level_ft FROM lakes WHERE lake = 'shadow-mountain'";
			expect(await env.DB.prepare(level).first('level_ft')).toBeNull();
			const { lakes: answers } = await response.json<{ lakes: Record<string, object> }>();
			expect(answers['shadow-mountain']).not.toHaveProperty('water');
			await finish();
		});
	});

	test('sends and remembers a critical notice when the caller hangs up', async () => {
		await request();
		clock(noon + 2 * day);
		usgs = state = usace = down;
		const ctx = createExecutionContext();
		const waitUntil = vi.spyOn(ctx, 'waitUntil');
		const extra = { NTFY_URL: 'https://ntfy.example', NTFY_TOPIC: 'made-up-topic' };
		void worker.fetch(incoming('/v1/levels'), { ...env, ...extra }, ctx);
		await waitUntil.mock.calls[0][0];

		expect(sent.filter(({ body }) => body.priority === 5)).toHaveLength(lakes.length);
		const { results } = await env.DB.prepare('SELECT alerted_at FROM lakes').all();
		expect(results).toEqual(lakes.map(() => ({ alerted_at: noon + 2 * day })));
	});

	describe('the timer', () => {
		async function tick(extra: object = {}) {
			const ctx = createExecutionContext();
			await worker.scheduled(createScheduledController(), { ...env, ...extra }, ctx);
			await waitOnExecutionContext(ctx);
		}

		test('does what a request does', async () => {
			await tick();
			expect(asked).toHaveLength(lakes.length);

			// The request finds it all done.
			expect(await (await request()).json()).toMatchObject({
				lakes: withEvery({ pueblo: { ...trusted, water: { level: 4862.13, unit: 'ft' } } }),
			});
			expect(asked).toHaveLength(lakes.length);
		});

		test('asks nothing when no lake is due', async () => {
			await request();
			vi.setSystemTime((attempt(1) - 1) * 1000);
			await tick();

			expect(asked).toHaveLength(lakes.length);
		});

		test('makes one attempt together with a request', async () => {
			await Promise.all([tick(), request(), tick()]);

			expect(asked).toHaveLength(lakes.length);
		});

		test('sends the notices', async () => {
			await tick();
			clock(noon + 2 * day);
			usgs = state = usace = down;
			await tick({ NTFY_URL: 'https://ntfy.example', NTFY_TOPIC: 'made-up-topic' });

			expect(sent.filter(({ body }) => body.priority === 5)).toHaveLength(lakes.length);
		});

		test('does not throw when the whole database is down', async () => {
			await tick(failing(/./));

			expect(asked).toEqual([]);
		});
	});

	test('hands the attempt to the runtime, to finish if the caller hangs up', async () => {
		const ctx = createExecutionContext();
		const waitUntil = vi.spyOn(ctx, 'waitUntil');
		const response = worker.fetch(incoming('/v1/levels'), env, ctx);
		await waitUntil.mock.calls[0][0];

		const settled = 'SELECT count(settled_at) AS n FROM lakes';
		expect(await env.DB.prepare(settled).first('n')).toBe(lakes.length);
		await response;
	});
});
