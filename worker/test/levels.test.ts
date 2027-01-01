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
		clock(attempt(1), [4861.9]);

		expect(await askOne()).toEqual({
			water: { level: 4861.9, unit: 'ft' },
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
			const read = at((await askOne(usgsLake)).read_at!);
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

test('always asks for 3 days', async () => {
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

describe('the level is the newest reading', () => {
	test('whichever way it moved, and however far', async () => {
		await askOne(usgsLake);
		for (const [i, feet] of [4861.9, 4755.2, 4890.37, 4861.7].entries()) {
			clock(noon + (i + 1) * hour, [feet]);

			expect(await askOne(usgsLake)).toMatchObject({
				water: { level: feet, unit: 'ft' },
				read_at: iso(noon + (i + 1) * hour),
			});
		}
	});

	test('even when it is a lone spike inside the range, until the next one', async () => {
		// The owner chose this on 2026-12-31: what the gauge says, with no filter of ours.
		clock(noon, [4766.9]);
		const spike = await askOne(usgsLake);
		expect(spike).toMatchObject({ water: { level: 4766.9, unit: 'ft' }, read_at: iso(noon) });
		expect(spike).not.toHaveProperty('error');

		clock(attempt(1), [4861.7, 4766.9]);
		expect(await askOne(usgsLake)).toMatchObject({
			water: { level: 4861.7, unit: 'ft' },
			read_at: iso(noon + quarter),
		});
	});

	test('in whatever order they come, and never one from the future', async () => {
		const ahead = { time: noon + 1, feet: 4870 };
		usgs = gives(usgsBody, () => [...feed([4862.5]), ahead].reverse());

		expect(await askOne(usgsLake)).toMatchObject({
			water: { level: 4862.5, unit: 'ft' },
			read_at: iso(noon),
		});
	});

	test.each([
		[[-999999, 4862.5], { water: { level: 4862.5, unit: 'ft' } }],
		[[4862.5, -999999], { error: 'READINGS_NOT_TRUSTED' }],
	])('and of %j for one time, the later', async (twice, answer) => {
		usgs = gives(usgsBody, () => [...feed(), ...twice.map((feet) => ({ time: noon, feet }))]);

		expect(await askOne(usgsLake)).toMatchObject(answer);
	});

	test('even when it is the only one', async () => {
		await askOne(usgsLake);
		clock(noon + 4 * hour);
		usgs = gives(usgsBody, () => feed([4859.2]).slice(-1));

		expect(await askOne(usgsLake)).toMatchObject({
			water: { level: 4859.2, unit: 'ft' },
			read_at: iso(noon + 4 * hour),
		});
	});

	test('unless it is 24 hours old', async () => {
		usgs = gives(usgsBody, () => [{ time: noon - day, feet: 4861.7 }]);
		expect(await askOne(usgsLake)).toEqual({
			error: 'READINGS_NOT_TRUSTED',
			try_again_after: iso(noon + hour),
		});

		vi.setSystemTime((noon + hour) * 1000);
		const time = noon + hour - day + 1;
		usgs = gives(usgsBody, () => [{ time, feet: 4861.7 }]);
		expect(await askOne(usgsLake)).toMatchObject({ water: trusted.water, read_at: iso(time) });
	});
});

test.each([4859.7, 4863.7])('takes a correction to %f ft of the reading it has', async (feet) => {
	await askOne(usgsLake);
	clock(attempt(1));
	usgs = gives(usgsBody, () => [...feed().filter(({ time }) => time < noon), { time: noon, feet }]);

	expect(await askOne(usgsLake)).toMatchObject({
		water: { level: feet, unit: 'ft' },
		read_at: iso(noon),
	});
});

test('forgets a reading the gauge has withdrawn', async () => {
	await askOne(usgsLake);
	const low = noon + 2 * hour;
	clock(low, [4859.2]);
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

describe('when the newest reading is a day old', () => {
	test('keeps the last level of a gauge that is silent, as its readings grow old', async () => {
		await askOne(usgsLake);
		const readings = feed();
		usgs = gives(usgsBody, () => readings);
		for (const time of [noon + 30 * hour, noon + 3 * day - 2 * minute]) {
			vi.setSystemTime(time * 1000);
			expect(await askOne(usgsLake)).toMatchObject({ ...trusted, error: 'READINGS_NOT_TRUSTED' });
		}
	});

	test('keeps the last level once the answer starts after its reading', async () => {
		await askOne(usgsLake);
		const readings = feed();
		usgs = gives(usgsBody, () => readings);
		vi.setSystemTime((noon + 4 * day) * 1000);

		expect(await askOne(usgsLake)).toMatchObject({ ...trusted, error: 'UPSTREAM_UNAVAILABLE' });
	});

	describe('and newer than the one of the last level', () => {
		/** The water falls 4 ft in the 14 hours after noon, and then the gauge stops. */
		const fell = (top: number) => () =>
			readings({ now: noon + 14 * hour, age: 0 }).map(({ time }) => ({
				time,
				feet: top - Math.max(0, (4 * (time - noon)) / (14 * hour)),
			}));

		test('serves no level at Shadow Mountain', async () => {
			const one = lakes.find(({ id }) => id === 'shadow-mountain')!;
			state = gives(stateBody, () => feed([], 8366));
			expect(await askOne(one)).toMatchObject({ water: { level: 8366 }, read_at: iso(noon) });

			vi.setSystemTime((noon + 40 * hour) * 1000);
			state = gives(stateBody, fell(8366));
			expect(await askOne(one)).toEqual({
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(noon + 41 * hour),
			});
		});

		test('serves no level of the first source when it is the second that has it', async () => {
			await askOne();
			vi.setSystemTime((noon + 40 * hour) * 1000);
			usgs = down;
			state = gives(stateBody, fell(4861.7));

			expect(await askOne()).not.toHaveProperty('water');
		});
	});

	test('serves no level once the reading of the last one is corrected', async () => {
		await askOne(usgsLake);
		vi.setSystemTime((noon + 30 * hour) * 1000);
		usgs = gives(usgsBody, () => [{ time: noon, feet: 4859.7 }]);

		expect(await askOne(usgsLake)).not.toHaveProperty('water');
	});

	test('takes a backup older than the level that is withdrawn', async () => {
		await askOne();
		clock(noon + hour);
		usgs = gives(usgsBody, () => feed().slice(0, -120));
		state = gives(stateBody, () => feed([], 4860.5).slice(0, -16));

		expect(await askOne()).toMatchObject({
			water: { level: 4860.5, unit: 'ft' },
			source: 'state',
			read_at: iso(noon - 3 * hour),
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
		['has only old readings', gives(usgsBody, () => feed().slice(0, -96))],
		['reads outside the range', gives(usgsBody, () => feed([4751.3]))],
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

	test('does not rest one whose readings are too old', async () => {
		usgs = gives(usgsBody, () => feed().slice(0, -96));
		await askOne();
		clock(attempt(1));

		expect(await askOne()).toMatchObject({ source: 'usgs' });
	});

	test('rests one an hour whose newest reading is outside the range', async () => {
		const asks = [];
		for (let time = noon; time <= noon + hour + 2 * minute; time += minute) {
			clock(time);
			usgs = gives(usgsBody, () => feed([4751.3]));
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

	test.each<[string, RegExp, number]>([
		['the answer, out of range', /INSERT INTO sources/, 4751],
		['the readings, out of range', /INSERT INTO readings/, 4751],
		['the readings, 4 ft lower', /INSERT INTO readings/, 4857.7],
		['the level, 4 ft lower', /level_ft = \?/, 4857.7],
	])('serves no level too high when it cannot write %s', async (_, statement, feet) => {
		await askOne(usgsLake);
		clock(attempt(1), [feet]);
		const none = { error: 'INTERNAL_ERROR', try_again_after: iso(attempt(1) + quarter) };
		const { body } = await levels(failing(statement), [usgsLake]);
		expect(body.lakes['test-lake']).toEqual(none);

		vi.setSystemTime((attempt(1) + minute) * 1000);
		expect(await askOne(usgsLake)).toEqual(none);
	});

	test('serves no level too high when it cannot even drop it', async () => {
		await askOne(usgsLake);
		clock(attempt(1), [4857.7]);
		const { body } = await levels(failing(/UPDATE lakes/), [usgsLake]);

		expect(body.lakes['test-lake']).not.toHaveProperty('water');
	});

	test('serves the level it has just taken when it cannot read it back', async () => {
		await askOne(usgsLake);
		clock(attempt(1), [4857.7]);
		const { body } = await levels(failing(/SELECT \* FROM lakes/), [usgsLake]);

		expect(body.lakes['test-lake']).toEqual({
			water: { level: 4857.7, unit: 'ft' },
			read_at: iso(noon + quarter),
			source: 'usgs',
			use_until: iso(noon + quarter + 7 * day),
			refresh_after: iso(attempt(2)),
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
		level: [14.44, 8845.64],
		lowest: [8, 8839.2],
		highest: [51.8, 8883],
		hours: 24,
	},
	{
		id: 'lake-isabel',
		gauge: lakeIsabel,
		zero: 8403.5,
		level: [73.02, 8476.52],
		lowest: [50, 8453.5],
		highest: [74, 8477.5],
		hours: 24,
	},
	{
		id: 'pinewood',
		gauge: pinewood,
		// It reads elevations.
		zero: 0,
		level: [6572.63, 6572.63],
		lowest: [6556, 6556],
		highest: [6581, 6581],
		hours: 3,
	},
])('for $id', ({ id, gauge, zero, level, lowest, highest, hours }) => {
	const one = lakes.find((lake) => lake.id === id)!;
	const real = recorded(gauge);
	const last = real.at(-1)!.time;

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
		expect(await askOne(lake)).toMatchObject({ water: { level: 6572.63, unit: 'ft' } });

		expect(asked).toHaveLength(1);
		const { results } = await env.DB.prepare('SELECT read_at FROM readings').all();
		expect(results).toHaveLength(real.length);
		expect(real.filter(({ time }) => time > last - 3 * day)).toHaveLength(864);
	});
});

test('takes the first reading after an outage during a fall at once', async () => {
	const pinewoodLake = lakes.find(({ id }) => id === 'pinewood')!;
	const step = 5 * minute;
	// Its real fall of 1.3 ft an hour, down to 6556.32 ft, after days at the level it starts from.
	const fall = recorded(pinewood).slice(0, 240);
	const end = fall.at(-1)!.time;
	const flat = Array.from({ length: 800 }, (_, i) => ({
		time: fall[0].time - (i + 1) * step,
		feet: fall[0].feet,
	}));
	const there = [...flat, ...fall].filter(({ time }) => time <= end - hour || time === end);
	vi.setSystemTime(end * 1000);
	state = gives(stateBody, () => there);

	expect(there.at(-1)!.feet).toBe(6556.32);
	expect(await askOne(pinewoodLake)).toMatchObject({
		water: { level: 6556.32 },
		read_at: iso(end),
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

		test('refuses elevations, which it adds its zero to, naming the station alone', async () => {
			state = gives(stateBody, () => feed([], 8861.44));

			expect(await finish([local])).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });
			expect(messages()).toEqual([
				"The state source (LOCAL) of test-lake gave readings outside the lake's range.",
			]);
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
		{ id: 'shadow-mountain', station: 'SHARESCO', spacing: quarter, min: 8333.1, max: 8369 },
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
		/** Falls through the lowest level at 14:00, and sits flat under it from 14:42. */
		const falls = (time: number) => Math.max(low, usual - (0.5 * Math.max(0, time - noon)) / hour);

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

		test('has a level again at the first reading back in range', async () => {
			const back = noon + 25 * hour;
			const returns = (time: number) => (time <= noon ? usual : time < back ? low : min);
			expect(await askAt(back - hour, returns)).toEqual(refused(back - hour));

			const answer = await askAt(back, returns);
			expect(answer).toMatchObject({ water: { level: min }, read_at: iso(back) });
			expect(answer).not.toHaveProperty('error');
		});

		test('has no level while it reads over the top', async () => {
			const rises = (time: number) => (time <= noon ? max - 0.5 : max + 0.5);
			expect(await askAt(noon, rises)).toMatchObject({ water: { level: max - 0.5 } });

			const time = noon + 2 * hour;
			expect(await askAt(time, rises)).toEqual(refused(time));
			expect(messages()).toEqual([outside]);
		});
	});

	test('drops the level for an hour at one reading of the backup outside the range', async () => {
		// The owner chose this on 2026-12-31: with no filter of ours, one bad reading is enough.
		await finish([lake]);
		clock(attempt(1));
		usgs = down;
		state = gives(stateBody, () => feed([0]));
		const dropped = { error: 'READINGS_NOT_TRUSTED', try_again_after: iso(attempt(1) + hour) };
		expect(await finish([lake])).toEqual(dropped);

		// The next good reading is there by now, and neither source is asked for it yet.
		clock(attempt(1) + hour - 1);
		usgs = down;
		expect(await finish([lake])).toEqual(dropped);
		clock(attempt(1) + hour);
		usgs = down;
		expect(await finish([lake])).toMatchObject({
			water: trusted.water,
			source: 'state',
			read_at: iso(noon + hour + quarter),
		});
	});

	test('drops the level when the backup read outside the range at that very time', async () => {
		await finish([lake]);
		clock(attempt(1));
		usgs = down;
		const readings = feed([], 4751).filter(({ time }) => time <= noon);
		state = gives(stateBody, () => readings);

		expect(await finish([lake])).not.toHaveProperty('water');
	});

	test('takes the backup, 15 minutes behind, when the first source gives a junk value', async () => {
		await finish([lake]);
		clock(attempt(1));
		usgs = gives(usgsBody, () => feed([-999999]));
		state = gives(stateBody, () => feed([], 4860).slice(0, -1));

		// Accepted, as a low risk: if the water has truly left the range, this older reading is served.
		const answer = await finish([lake]);
		expect(answer).toMatchObject({
			water: { level: 4860, unit: 'ft' },
			source: 'state',
			read_at: iso(noon),
		});
		expect(answer).not.toHaveProperty('error');
	});

	test('keeps the level of one source when the other read under the range before it', async () => {
		await finish([lake]);
		clock(noon + 2 * hour);
		usgs = down;
		state = gives(stateBody, () => feed([], 4751).filter(({ time }) => time < noon));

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

		test('takes the one hour the Corps has left a value', async () => {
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

			expect(await finish([navajoLake])).toMatchObject({
				water: { level: 6076, unit: 'ft' },
				read_at: iso(noon + hour),
			});
			expect(sent).toEqual([]);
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
			vi.setSystemTime((noon + minute) * 1000);

			expect(await finish([navajoLake])).toHaveProperty('water');
			expect(await finish([moved])).not.toHaveProperty('water');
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

		test('takes the newest hour that has a value', async () => {
			usace = () => {
				const values = hourly().map(({ time, feet }) =>
					time > noon - 3 * hour ? [time * 1000, null, 5] : [time * 1000, feet, 3],
				);
				return Response.json({ units: 'ft', values });
			};

			expect(await finish([navajoLake])).toMatchObject({
				water: served.water,
				read_at: iso(noon - 3 * hour),
			});
			expect(sent).toEqual([]);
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
		["gave readings outside the lake's range", gives(usgsBody, () => feed([], -999999))],
	])('says that a source %s', async (what, answer) => {
		usgs = answer;
		await finish();

		expect(messages()).toEqual([`The usgs source (USGS-07099350) of test-lake ${what}.`]);
	});

	describe('when a source goes on failing', () => {
		const usual = gives(usgsBody, () => feed());
		/** Attempts an hour apart, each with the next answer. */
		async function follow(...answers: Answer[]) {
			for (const answer of answers) {
				vi.setSystemTime(Date.now() + hour * 1000);
				usgs = answer;
				await finish();
			}
		}

		test('sends a warning at each attempt, until one gives a level', async () => {
			await follow(down, down);
			expect(messages()).toEqual([warning.message, warning.message]);

			await follow(usual);
			expect(asked).toHaveLength(3);
			expect(sent).toHaveLength(2);
		});

		test('says at each attempt what the reason is then', async () => {
			await follow(
				down,
				gives(usgsBody, () => feed([0])),
				gives(usgsBody, () => feed().slice(0, -96)),
				() => new Response('<html>'),
				down,
			);

			const source = 'The usgs source (USGS-07099350) of test-lake';
			expect(messages()).toEqual([
				warning.message,
				`${source} gave readings outside the lake's range.`,
				`${source} gave only old readings.`,
				`${source} answered with nothing that can be read as readings.`,
				warning.message,
			]);
		});

		test('warns of the first source each time, while the second serves', async () => {
			for (let time = noon; time <= noon + 6 * hour; time += quarter) {
				clock(time);
				usgs = down;
				expect(await finish([lake])).toMatchObject({ water: trusted.water, source: 'state' });
			}

			const tries = hosts().filter((host) => host === 'usgs').length;
			expect(tries).toBeGreaterThan(5);
			expect(messages()).toEqual(Array(tries).fill(warning.message));
		});

		test('warns each hour for 14 days of Pinewood under its range', async () => {
			const pinewoodLake = lakes.find(({ id }) => id === 'pinewood')!;
			for (let time = noon; time <= noon + 14 * day; time += hour) {
				vi.setSystemTime(time * 1000);
				state = gives(stateBody, () =>
					readings({ now: time, age: 0, step: 5 * minute, rest: 6555.65 }),
				);
				await finish([pinewoodLake]);
			}

			expect(asked).toHaveLength(14 * 24 + 1);
			expect(messages()).toEqual(
				Array(14 * 24 + 1).fill(
					"The state source (PINRESCO) of pinewood gave readings outside the lake's range.",
				),
			);
		});

		test.each<[string, Answer]>([
			['an HTTP error', down],
			['readings out of range', gives(usgsBody, () => feed([-999999]))],
			['old readings', gives(usgsBody, () => feed().slice(0, -96))],
		])('sends 24 warnings in 24 hours of %s', async (_, answer) => {
			for (let time = noon; time < noon + day; time += minute) {
				vi.setSystemTime(time * 1000);
				usgs = answer;
				await finish();
			}

			expect(sent.filter(({ body }) => body.priority === 3)).toHaveLength(24);
		});

		test('sends one an hour about a source asked every 15 minutes', async () => {
			for (let time = noon; time < noon + day; time += minute) {
				clock(time);
				usgs = gives(usgsBody, () => feed().slice(0, -96));
				await finish([lake]);
			}

			expect(hosts().filter((host) => host === 'usgs')).toHaveLength(96);
			expect(sent).toHaveLength(24);
		});

		test('stays quiet within the hour, even when the source gave a level in between', async () => {
			const old = gives(usgsBody, () => feed().slice(0, -96));
			const usual = gives(usgsBody, () => feed());
			for (const [i, answer] of [old, usual, old].entries()) {
				clock(noon + i * 20 * minute);
				usgs = answer;
				expect(await finish([lake])).toMatchObject({ source: answer === usual ? 'usgs' : 'state' });
			}

			expect(sent).toHaveLength(1);
		});

		// Old readings, as a source that gives those does not rest.
		test.each([hour, hour - 1])('warns every time when asked %i seconds apart', async (apart) => {
			for (let i = 0; i < 24; i++) {
				clock(noon + i * apart);
				usgs = gives(usgsBody, () => feed().slice(0, -96));
				await finish([lake]);
			}

			expect(hosts().filter((host) => host === 'usgs')).toHaveLength(24);
			expect(sent).toHaveLength(24);
		});

		test.each<[string, typeof ntfy]>([
			['refuses it', () => new Response('', { status: 500 })],
			['cannot be reached', () => Promise.reject(new TypeError('offline'))],
		])('sends it again at the next attempt when the server %s', async (_, answer) => {
			ntfy = answer;
			for (let i = 0; i < 3; i++) {
				clock(noon + i * 20 * minute);
				usgs = gives(usgsBody, () => feed().slice(0, -96));
				await finish([lake]);
				ntfy = i === 0 ? () => new Response('{}') : ntfy;
			}

			expect(hosts().filter((host) => host === 'usgs')).toHaveLength(3);
			expect(sent).toHaveLength(2);
		});
	});

	test('warns of readings too old for a level', async () => {
		usgs = gives(usgsBody, () => feed().slice(0, -96));

		expect(await finish()).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });
		expect(messages()).toEqual([
			'The usgs source (USGS-07099350) of test-lake gave only old readings.',
		]);
	});

	test('warns of readings that are all dated in the future', async () => {
		usgs = gives(usgsBody, () => [{ time: noon + hour, feet: 4861.7 }]);
		await finish();

		expect(messages()).toEqual([
			'The usgs source (USGS-07099350) of test-lake gave only readings dated in the future.',
		]);
	});

	test('warns of readings past the life of a level at a lake that gives it only 3 hours', async () => {
		const pinewoodLake = lakes.find(({ id }) => id === 'pinewood')!;
		const last = recorded(pinewood).at(-1)!.time;
		state = gives(stateBody, () => recorded(pinewood));
		vi.setSystemTime((last + 3 * hour) * 1000);
		expect(await finish([pinewoodLake])).toHaveProperty('water');
		expect(sent).toEqual([]);

		vi.setSystemTime((last + 4 * hour) * 1000);
		expect(await finish([pinewoodLake])).not.toHaveProperty('water');
		expect(messages()).toEqual(['The state source (PINRESCO) of pinewood gave only old readings.']);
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

		test('sends none while a gauge whose clock is an hour ahead gives a level', async () => {
			await finish();
			for (let i = 1; i <= 72; i++) {
				clock(noon + i * hour);
				const ahead = feed().map(({ time, feet }) => ({ time: time + hour, feet }));
				usgs = gives(usgsBody, () => ahead);
				expect(await finish()).toMatchObject({ water: trusted.water });
			}

			expect(sent).toEqual([]);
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
