import { createExecutionContext, waitOnExecutionContext } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import worker from '../src/index';
import type { Lake } from '../src/lake';
import lakes from '../src/lakes';
import { levels } from '../src/levels';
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
	stateBody,
	stateLake,
	usgsBody,
} from './fixtures';

type Answer = () => Response | Promise<Response>;

const down: Answer = () => new Response('', { status: 503 });
const quarter = 15 * minute;

/** What each service does when it is asked. */
let usgs: Answer;
let state: Answer;
let asked: URL[];

/** Three days up to now of a gauge read each quarter hour, whose readings are there at once. */
function feed(newest: number[] = [], rest = 4861.7) {
	const now = Math.floor(Date.now() / 1000);
	return readings({ now: now - (now % quarter), age: 0, newest, rest });
}

/** Moves the clock, with both gauges at 4861.7 ft but for the `newest` readings. */
function clock(time: number, newest?: number[]) {
	vi.setSystemTime(time * 1000);
	usgs = () => new Response(usgsBody(feed(newest)));
	state = () => new Response(stateBody(feed(newest)));
}

/** When each attempt after the first one, at noon, is due. */
const attempt = (i: number) => noon + i * quarter + minute;

beforeEach(() => {
	vi.useFakeTimers({ toFake: ['Date'] });
	clock(noon);
	asked = [];
	vi.stubGlobal('fetch', async (url: string) => {
		asked.push(new URL(url));
		return url.startsWith('https://api.waterdata.usgs.gov/') ? usgs() : state();
	});
});

afterEach(() => vi.useRealTimers());

const ask = async (...lakes: Lake[]) => (await levels(env, lakes)).body.lakes;
const askOne = async (one = lake) => (await ask(one))[one.id];
const hosts = () =>
	asked.map(({ hostname }) => (hostname === 'dwr.state.co.us' ? 'state' : 'usgs'));

const trusted = {
	level_ft: 4861.7,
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
			level_ft: 4861.85,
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
		expect(await askOne()).toMatchObject({ level_ft: 4861.7 });
	});

	test('waits an hour when the spacing cannot be told', async () => {
		const uneven = feed().map(({ time, feet }, i) => ({ time: time - ((i * i) % 11) * 37, feet }));
		usgs = () => new Response(usgsBody(uneven));

		expect(await askOne()).toMatchObject({ level_ft: 4861.7, refresh_after: iso(noon + hour) });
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

		expect(await askOne()).toEqual({
			error: 'UPSTREAM_UNAVAILABLE',
			try_again_after: iso(noon + minute),
		});
		release(new Response(usgsBody(feed())));
		expect(await first).toMatchObject({ level_ft: 4861.7 });
		expect(asked).toHaveLength(1);
	});

	test('gives each lake its own time', async () => {
		await askOne();
		clock(noon + 10 * minute);
		const answer = await ask(lake, stateLake);

		expect(asked).toHaveLength(2);
		expect(answer['test-lake'].refresh_after).toBe(iso(attempt(1)));
		// Its noon reading was first seen at 12:10, so the 12:15 is looked for after 12:25.
		expect(answer['state-lake'].refresh_after).toBe(iso(noon + 26 * minute));
	});
});

describe('the window asked for', () => {
	const from = () => asked.at(-1)!.searchParams.get('datetime');

	test('is 3 days with an empty log, then a day before the last reading', async () => {
		await askOne();
		expect(from()).toBe('2027-05-29T00:00:00Z/..');

		clock(attempt(1));
		await askOne();
		expect(from()).toBe('2027-05-31T00:00:00Z/..');
	});

	test('is never over 3 days', async () => {
		await askOne();
		clock(noon + 2.5 * day);
		await askOne();

		expect(from()).toBe('2027-06-01T00:00:00Z/..');
	});

	test('stays at 3 days while the log has too few to judge by', async () => {
		usgs = () => new Response(usgsBody(feed().slice(-100)));
		await askOne();
		clock(attempt(1));

		expect(await askOne()).toMatchObject({ level_ft: 4861.7, source: 'usgs' });
		expect(from()).toBe('2027-05-29T00:00:00Z/..');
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
		['has too few readings', () => new Response(usgsBody(feed().slice(-100)))],
		['sticks on a wrong value', () => new Response(usgsBody(feed(filled(20, 4766.9))))],
		['sends its no-data value', () => new Response(usgsBody(feed([], -999999)))],
	])('asks the second when the first %s, and goes by its times', async (_, answer) => {
		usgs = answer;

		expect(await askOne()).toEqual({
			...trusted,
			source: 'state',
			refresh_after: iso(attempt(1)),
		});
		expect(hosts()).toEqual(['usgs', 'state']);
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
		const { sources } = lake.gauge;
		const usgsLake = { ...lake, gauge: { ...lake.gauge, sources: sources.slice(0, 1) } };
		usgs = down;
		const answer = await ask(usgsLake, stateLake);

		expect(answer['test-lake'].error).toBe('UPSTREAM_UNAVAILABLE');
		expect(answer['state-lake']).toMatchObject({ level_ft: 4861.7, source: 'state' });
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
		const answers = await follow(noon + 8 * hour + minute, noon + 6 * hour);

		// The middle of the last 8 is good until the 4th bad one.
		const last = {
			...trusted,
			read_at: iso(noon + 45 * minute),
			use_until: iso(noon + 45 * minute + 7 * day),
		};
		expect(answers.get(attempt(3))).toEqual({ ...last, refresh_after: iso(attempt(4)) });
		for (let i = 1; i <= 7; i++) {
			const time = noon + i * hour + minute;
			expect(answers.get(time)).toEqual({
				...last,
				error: 'READINGS_NOT_TRUSTED',
				try_again_after: iso(time + hour),
			});
		}
		const recovered = answers.get(noon + 8 * hour + minute);
		expect(recovered).toMatchObject({ level_ft: 4861.7, read_at: iso(noon + 8 * hour) });
		expect(recovered).not.toHaveProperty('error');

		const low = 'SELECT count(*) AS n FROM readings WHERE source = ? AND feet = 4811.7';
		expect(await env.DB.prepare(low).bind('usgs').first('n')).toBe(24);
	});

	test('accepts it after a day and a half, since it must be real', async () => {
		const answers = await follow(noon + 37 * hour + minute);

		expect(answers.get(noon + 36 * hour + minute)).toMatchObject({
			level_ft: 4861.7,
			error: 'READINGS_NOT_TRUSTED',
		});
		const accepted = answers.get(noon + 37 * hour + minute);
		expect(accepted).toMatchObject({ level_ft: 4811.7, read_at: iso(noon + 37 * hour) });
		expect(accepted).not.toHaveProperty('error');
	});
});

test('believes a correction of a logged reading', async () => {
	clock(noon, filled(20, 4811.7));
	expect(await askOne()).toMatchObject({ error: 'READINGS_NOT_TRUSTED' });

	clock(noon + hour);
	expect(await askOne()).toMatchObject({ level_ft: 4861.7, read_at: iso(noon + hour) });
});

test('stops asking and serving a source taken out of the lake file', async () => {
	usgs = down;
	expect(await askOne()).toMatchObject({ level_ft: 4861.7, source: 'state' });
	const without = { ...lake, gauge: { ...lake.gauge, sources: [lake.gauge.sources[0]] } };

	expect(await askOne(without)).not.toHaveProperty('level_ft');
	clock(attempt(1));
	usgs = down;
	asked = [];
	expect(await askOne(without)).not.toHaveProperty('level_ft');
	expect(hosts()).toEqual(['usgs']);
});

test('answers for a new lake file with no other change', async () => {
	await ask(lake);
	const answer = await ask(lake, { ...lake, id: 'new-lake' });

	expect(Object.keys(answer)).toEqual(['test-lake', 'new-lake']);
	expect(answer['new-lake']).toMatchObject({ level_ft: 4861.7 });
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
		usgs = () => new Response(usgsBody(feed([], 4862.13)));
		state = () => new Response(stateBody(feed([], 8366.02)));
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
			lakes: {
				pueblo: {
					level_ft: 4862.13,
					read_at: '2027-06-01T12:00:00Z',
					source: 'usgs',
					use_until: '2027-06-08T12:00:00Z',
					refresh_after: '2027-06-01T12:16:00Z',
				},
				'shadow-mountain': {
					level_ft: 8366.02,
					read_at: '2027-06-01T12:00:00Z',
					source: 'state',
					use_until: '2027-06-08T12:00:00Z',
					refresh_after: '2027-06-01T12:16:00Z',
				},
			},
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
			lakes: {
				pueblo: {
					level_ft: 4862.13,
					read_at: '2027-06-01T12:15:00Z',
					source: 'usgs',
					use_until: '2027-06-08T12:15:00Z',
					refresh_after: '2027-06-01T12:31:00Z',
				},
				'shadow-mountain': {
					level_ft: 8366.02,
					read_at: '2027-06-01T12:00:00Z',
					source: 'state',
					use_until: '2027-06-08T12:00:00Z',
					error: 'UPSTREAM_UNAVAILABLE',
					try_again_after: '2027-06-01T13:16:00Z',
				},
			},
		});
		expect(response.headers.get('Cache-Control')).toBe('public, max-age=900');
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
