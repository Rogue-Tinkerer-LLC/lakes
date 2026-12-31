import { afterEach, describe, expect, test, vi } from 'vitest';
import { ask, parseState, parseUsace, parseUsgs } from '../src/upstream';
import { at, lake, stateBody, usace, usaceBody, usgsBody } from './fixtures';
import navajo from './navajo.json';

const [usgs, state] = lake.gauge.sources;
const reading = { time: at('2027-06-01T11:45:00Z'), feet: 4861.75 };

describe('parseState', () => {
	const body = (rows: unknown[]) => JSON.stringify({ ResultList: rows });
	const row = (changes = {}) => ({
		measDateTime: '2027-06-01T05:45:00-06:00',
		measValue: 4861.75,
		measUnit: 'ft',
		...changes,
	});

	test('reads the time with its offset', () => {
		expect(parseState(body([row()]))).toEqual([reading]);
	});

	test('takes a whole number and a unit in capitals', () => {
		expect(parseState(body([row({ measValue: 4861, measUnit: 'FT' })]))[0].feet).toBe(4861);
	});

	test('skips malformed readings and keeps the rest', () => {
		const rows = [
			null,
			'text',
			{},
			row({ measDateTime: null }),
			row({ measDateTime: 'yesterday' }),
			row({ measDateTime: '2027-06-01T05:45:00' }),
			row({ measDateTime: '2027-06-01' }),
			row({ measDateTime: '2027-13-01T05:45:00-06:00' }),
			row({ measValue: null }),
			row({ measValue: '4861.7' }),
			row({ measUnit: null }),
			row({ measUnit: 'm', measValue: 1482 }),
			row(),
		];
		expect(parseState(body(rows))).toEqual([reading]);
	});

	test.each(['2027-02-29', '2027-02-31', '2027-04-31'])(
		'takes no reading from %s, a day that does not exist',
		(date) => {
			expect(parseState(body([row({ measDateTime: `${date}T05:45:00-07:00` })]))).toEqual([]);
		},
	);

	test('takes one from a leap day', () => {
		const time = '2028-02-29T23:45:00-07:00';
		expect(parseState(body([row({ measDateTime: time })]))[0].time).toBe(at(time));
	});

	test.each(['[]', 'null', '{}', '{"ResultList": {}}'])('finds nothing in %s', (text) => {
		expect(parseState(text)).toEqual([]);
	});
});

describe('parseUsgs', () => {
	const body = (rows: unknown[]) => JSON.stringify({ features: rows });
	const row = (changes = {}) => ({
		type: 'Feature',
		properties: {
			time: '2027-06-01T11:45:00+00:00',
			value: '4861.75',
			unit_of_measure: 'ft',
			...changes,
		},
	});

	test('reads the text value and the UTC time', () => {
		expect(parseUsgs(body([row()]))).toEqual([reading]);
	});

	test('converts a time in another zone', () => {
		expect(parseUsgs(body([row({ time: '2027-06-01T05:45:00-06:00' })]))).toEqual([reading]);
	});

	test('skips malformed readings and keeps the rest', () => {
		const rows = [
			null,
			'text',
			{},
			{ properties: null },
			{ properties: {} },
			row({ time: null }),
			row({ time: 'yesterday' }),
			row({ time: '2027-06-01T11:45:00' }),
			row({ time: '2027-04-31T11:45:00+00:00' }),
			row({ value: null }),
			row({ value: '' }),
			row({ value: ' ' }),
			row({ value: 'Eqp' }),
			row({ value: 'Infinity' }),
			row({ value: 4861.75 }),
			row({ unit_of_measure: null }),
			row({ unit_of_measure: 'm', value: '1482.0' }),
			row(),
		];
		expect(parseUsgs(body(rows))).toEqual([reading]);
	});

	test.each(['[]', 'null', '{}', '{"features": {}}'])('finds nothing in %s', (text) => {
		expect(parseUsgs(text)).toEqual([]);
	});
});

describe('parseUsace', () => {
	const row = [reading.time * 1000, 4861.75, 3];
	const body = (changes = {}) => JSON.stringify({ units: 'ft', values: [row], ...changes });

	test('reads every row of a real answer, with no datum offset', () => {
		const offset = { 'to-datum': 'NAVD-88', value: 3.589 };
		expect(navajo['vertical-datum-info'].offsets).toMatchObject([offset]);
		const readings = parseUsace(JSON.stringify(navajo));

		expect(readings).toHaveLength(navajo.total);
		expect(readings[0]).toEqual({ time: at('2026-12-28T23:00:00Z'), feet: 6076.559999999999 });
		expect(readings.at(-1)).toEqual({ time: at('2026-12-31T21:00:00Z'), feet: 6076.61 });
	});

	test('ignores the quality code', () => {
		const values = [0, 3, 5, -2147480957, null].map((code) => [row[0], row[1], code]);
		expect(parseUsace(body({ values }))).toEqual(values.map(() => reading));
	});

	test('skips malformed readings and keeps the rest', () => {
		const values = [
			null,
			'text',
			{},
			[],
			[row[0]],
			[row[0], null, 5],
			[row[0], '4861.7', 3],
			[null, 4861.75, 3],
			['2027-06-01T11:45:00Z', 4861.75, 3],
			row,
		];
		expect(parseUsace(body({ values }))).toEqual([reading]);
	});

	test.each([
		'[]',
		'null',
		'{}',
		body({ units: 'm' }),
		body({ units: undefined }),
		body({ values: undefined }),
		body({ values: {} }),
	])('finds nothing in %s', (text) => {
		expect(parseUsace(text)).toEqual([]);
	});
});

describe('ask', () => {
	function answer(make: () => Response | Promise<Response>) {
		const fetch = vi.fn<(url: string, init: RequestInit) => Promise<Response>>(async () => make());
		vi.stubGlobal('fetch', fetch);
		return fetch;
	}

	afterEach(() => vi.useRealTimers());

	const since = at('2026-12-25T05:50:00Z');

	test('asks the USGS from the start of the day', async () => {
		const fetch = answer(() => new Response(usgsBody([reading])));

		expect(await ask(usgs, since, {}, 1000)).toEqual([reading]);
		expect(fetch.mock.calls[0][0]).toBe(
			'https://api.waterdata.usgs.gov/ogcapi/v1/collections/continuous/items?f=json' +
				'&monitoring_location_id=USGS-07099350&parameter_code=62614' +
				'&datetime=2026-12-25T00%3A00%3A00Z%2F..' +
				'&properties=time%2Cvalue%2Cunit_of_measure&skipGeometry=true&limit=1000',
		);
	});

	test('asks the state from the start of the day in Colorado', async () => {
		const fetch = answer(() => new Response(stateBody([reading])));

		expect(await ask(state, since, {}, 1000)).toEqual([reading]);
		expect(fetch.mock.calls[0][0]).toBe(
			'https://dwr.state.co.us/Rest/GET/api/v2/telemetrystations/telemetrytimeseriesraw/' +
				'?format=json&abbrev=PUERESCO&parameter=ELEV&startDate=12%2F24%2F2026' +
				'&fields=measDateTime%2CmeasValue%2CmeasUnit&dateFormat=tSeparated',
		);
	});

	test('asks the Corps of Engineers for the time from then to now', async () => {
		vi.useFakeTimers({ toFake: ['Date'], now: at('2026-12-28T05:50:00Z') * 1000 });
		const fetch = answer(() => new Response(usaceBody([reading])));

		expect(await ask(usace, since, {}, 1000)).toEqual([reading]);
		expect(fetch.mock.calls[0][0]).toBe(
			'https://cwms-data.usace.army.mil/cwms-data/timeseries' +
				'?office=SPA&name=Navajo.Elev.Inst.1Hour.0.DCP-rev&unit=ft' +
				'&begin=2026-12-25T05%3A50%3A00.000Z&end=2026-12-28T05%3A50%3A00.000Z',
		);
	});

	test('says who asks, and nothing else, without a key', async () => {
		const fetch = answer(() => new Response('{}'));
		await ask(usgs, since, {}, 1000);
		await ask(state, since, {}, 1000);

		for (const [, init] of fetch.mock.calls) {
			expect(init.headers).toEqual({
				'User-Agent': 'lakes-levels (+https://github.com/Rogue-Tinkerer-LLC/lakes)',
			});
			expect(init.redirect).toBe('manual');
		}
	});

	test('sends the Corps of Engineers no key, but the format to answer in', async () => {
		const fetch = answer(() => new Response('{}'));
		await ask(usace, since, { USGS_API_KEY: 'usgs-secret', DWR_API_KEY: 'dwr-secret' }, 1000);

		expect(fetch.mock.calls[0][1]).toMatchObject({ redirect: 'manual' });
		expect(fetch.mock.calls[0][1].headers).toEqual({
			'User-Agent': 'lakes-levels (+https://github.com/Rogue-Tinkerer-LLC/lakes)',
			Accept: 'application/json;version=2',
		});
	});

	test('sends each service its own key, in a header only', async () => {
		const fetch = answer(() => new Response('{}'));
		const keys = { USGS_API_KEY: 'usgs-secret', DWR_API_KEY: 'dwr-secret' };
		await ask(usgs, since, keys, 1000);
		await ask(state, since, keys, 1000);

		const [[usgsUrl, usgsInit], [stateUrl, stateInit]] = fetch.mock.calls;
		expect(usgsInit.headers).toMatchObject({ 'X-Api-Key': 'usgs-secret' });
		expect(JSON.stringify(usgsInit.headers)).not.toContain('dwr-secret');
		expect(stateInit.headers).toMatchObject({ Token: 'dwr-secret' });
		expect(JSON.stringify(stateInit.headers)).not.toContain('usgs-secret');
		expect(usgsUrl + stateUrl).not.toContain('secret');
	});

	// Good for any service, so that only the status can refuse it.
	const good = JSON.stringify({
		...JSON.parse(usgsBody([reading])),
		...JSON.parse(stateBody([reading])),
		...JSON.parse(usaceBody([reading])),
	});
	const unread = 'answered with nothing that can be read as readings';
	test.each<[string, () => Response | Promise<Response>, string]>([
		['no connection', () => Promise.reject(new TypeError('offline')), 'gave no answer'],
		['a status of 403', () => new Response(good, { status: 403 }), 'answered with HTTP status 403'],
		['a status of 429', () => new Response(good, { status: 429 }), 'answered with HTTP status 429'],
		[
			'no records',
			() => new Response('returns zero records', { status: 404 }),
			'answered with HTTP status 404',
		],
		['a redirect', () => new Response(null, { status: 302 }), 'answered with HTTP status 302'],
		['a server error', () => new Response(good, { status: 500 }), 'answered with HTTP status 500'],
		['a page that is not JSON', () => new Response('<html>'), unread],
		['another shape', () => new Response('{"value": 4861}'), unread],
	])('says what went wrong after %s', async (_, make, why) => {
		answer(make);

		expect(await ask(usgs, since, {}, 1000)).toBe(why);
		expect(await ask(state, since, {}, 1000)).toBe(why);
		expect(await ask(usace, since, {}, 1000)).toBe(why);
	});

	test('gives up at the timeout', async () => {
		const fetch = vi.fn(
			(_: string, { signal }: RequestInit) =>
				new Promise((_, reject) => signal!.addEventListener('abort', () => reject(signal!.reason))),
		);
		vi.stubGlobal('fetch', fetch);

		expect(await ask(usgs, since, {}, 20)).toBe('took too long to answer');
		expect(fetch.mock.calls[0][1].signal?.reason).toMatchObject({ name: 'TimeoutError' });
	});
});
