import { env } from 'cloudflare:workers';
import { describe, expect, test } from 'vitest';
import { gaugeId } from '../src/lake';
import { append, logged } from '../src/log';
import { lake, noon, stateLake, usace } from './fixtures';

const [usgs, state] = lake.gauge.sources;
const all = (source = usgs) => logged(env.DB, lake, source, 0, noon);
const count = () => env.DB.prepare('SELECT count(*) AS n FROM readings').first<number>('n');

test('writes a reading once, however often it is seen', async () => {
	const reading = { time: noon - 900, feet: 4861.7 };
	await append(env.DB, lake, usgs, [reading], noon);
	await append(env.DB, lake, usgs, [reading, { time: noon, feet: 4861 }], noon + 900);

	expect(await all()).toEqual([
		{ ...reading, seen: noon, missing: null },
		{ time: noon, feet: 4861, seen: noon + 900, missing: null },
	]);
});

test('adds each change of a reading after the one before, and overwrites none', async () => {
	for (const [i, feet] of [4861.7, 4766.9, 4766.9, 4861.7].entries()) {
		await append(env.DB, lake, usgs, [{ time: noon, feet }], noon + i);
	}

	expect(await all()).toEqual([
		{ time: noon, feet: 4861.7, seen: noon, missing: null },
		{ time: noon, feet: 4766.9, seen: noon + 1, missing: null },
		{ time: noon, feet: 4861.7, seen: noon + 3, missing: null },
	]);
});

test('keeps the last of two readings for one time in one answer', async () => {
	const twice = [4766.9, 4861.7].map((feet) => ({ time: noon, feet }));
	await append(env.DB, lake, usgs, twice, noon);
	await append(env.DB, lake, usgs, twice, noon);

	expect(await all()).toEqual([{ time: noon, feet: 4861.7, seen: noon, missing: null }]);
});

test('keeps lakes, sources, stations, parameters, and offices apart', async () => {
	const reading = { time: noon, feet: 4861.7 };
	await append(env.DB, lake, usgs, [reading], noon);
	await append(env.DB, lake, state, [reading], noon);
	await append(env.DB, lake, { ...usgs, station: 'ANOTHER' }, [reading], noon);
	await append(env.DB, lake, { ...usgs, parameter: '00001' }, [reading], noon);
	await append(env.DB, lake, usace, [reading], noon);
	await append(env.DB, lake, { ...usace, office: 'SPK' }, [reading], noon);
	await append(env.DB, stateLake, usgs, [reading], noon);

	expect(await count()).toBe(7);
	expect(await all(usgs)).toHaveLength(1);
	expect(await all(state)).toHaveLength(1);
	expect(await all(usace)).toHaveLength(1);
});

test('gives only the time asked for, both ends included', async () => {
	const readings = [1, 2, 3, 4].map((time) => ({ time, feet: 4861.7 }));
	await append(env.DB, lake, usgs, readings, noon);

	expect((await logged(env.DB, lake, usgs, 2, 3)).map(({ time }) => time)).toEqual([2, 3]);
});

test('takes a whole answer at once', async () => {
	const readings = Array.from({ length: 1000 }, (_, i) => ({ time: i, feet: 4861.7 }));
	await append(env.DB, lake, usgs, readings, noon);

	expect(await count()).toBe(1000);
});

describe('when a reading was still missing', () => {
	const answeredAt = (time: number) =>
		env.DB.prepare(
			`INSERT INTO sources (lake, source, station, answered_at) VALUES (?, ?, ?, ?)
			ON CONFLICT DO UPDATE SET answered_at = excluded.answered_at`,
		)
			.bind(lake.id, usgs.kind, gaugeId(usgs), time)
			.run();
	const reading = (time: number, feet = 4861.7) => ({ time, feet });

	test('is the answer before, for a reading newer than all in it', async () => {
		await append(env.DB, lake, usgs, [reading(noon - 900)], noon - 600);
		await answeredAt(noon - 600);
		await append(env.DB, lake, usgs, [reading(noon - 900), reading(noon)], noon);

		expect((await all()).map(({ missing }) => missing)).toEqual([null, noon - 600]);
	});

	test('is not told of one that fills a gap, or of a correction', async () => {
		await append(env.DB, lake, usgs, [reading(noon - 900), reading(noon - 300)], noon - 200);
		await answeredAt(noon - 200);
		await append(env.DB, lake, usgs, [reading(noon - 600), reading(noon - 300, 4861)], noon);

		expect((await all()).map(({ missing }) => missing)).toEqual([null, null, null, null]);
	});
});
