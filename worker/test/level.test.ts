import { describe, expect, test } from 'vitest';
import type { Lake } from '../src/lake';
import { chooseLevel } from '../src/level';
import type { Reading } from '../src/reading';
import { day, filled, hour, lake, minute, noon, readings } from './fixtures';

const choose = (readings: Reading[], gauge: Partial<Lake['gauge']> = {}) =>
	chooseLevel(readings, { ...lake, gauge: { ...lake.gauge, ...gauge } }, noon);

test('takes the middle of the last 8 readings, dated by the newest', () => {
	const newest = [4862.8, 4862.7, 4862.6, 4862.5, 4862.3, 4862.2];

	expect(choose(readings({ newest }))).toEqual({
		time: noon - 20 * minute,
		feet: 4862.4,
		from: readings({ newest }).slice(-8),
	});
});

test.each([
	['a spike down inside the range', [4767]],
	['a spike up inside the range', [4890]],
	['three spikes', [4767, 4890, 4767]],
	['zeros', [0, 0, 0]],
	['readings above the lake', [4992.7, 6110.7, 4898.8]],
])('ignores %s', (_, newest) => {
	expect(choose(readings({ newest }))!.feet).toBe(4861.7);
});

test('ignores the bad reading of October 13, 2026', () => {
	// The feed's own numbers, newest first. The lake stood at 4858.2 ft.
	const newest = [4766.9, 4858.17, 4858.17, 4858.16, 4858.16, 4858.17, 4858.16, 4858.16];

	expect(choose(readings({ newest, rest: 4858.16 }))!.feet).toBeCloseTo(4858.16, 1);
});

test('gives no level when half of the last 8 are bad', () => {
	expect(choose(readings({ newest: filled(3, 4766.9) }))!.feet).toBe(4861.7);
	for (const bad of [4, 5, 8, 20]) {
		expect(choose(readings({ newest: filled(bad, 4766.9) })), `${bad} bad`).toBeNull();
	}
});

test.each([
	['under', 0],
	['over', 4898.8],
])('gives no level when most of the last 8 are %s the range', (_, feet) => {
	expect(choose(readings({ newest: filled(3, feet) }))!.feet).toBe(4861.7);
	for (const bad of [5, 8, 40]) {
		expect(choose(readings({ newest: filled(bad, feet) })), `${bad} bad`).toBeNull();
	}
});

test('dates the level by the newest usable reading', () => {
	expect(choose(readings({ newest: [0, 0] }))!.time).toBe(noon - 50 * minute);
});

test.each([2, 12, 24])('refuses a value stuck for %i hours', (hours) => {
	expect(choose(readings({ newest: filled(hours * 4, 4766.6) }))).toBeNull();
	expect(choose(readings({ newest: filled(hours * 4, 4884) }))).toBeNull();
});

test('accepts a changed value once it is most of the last 3 days', () => {
	expect(choose(readings({ newest: filled(143, 4855) }))).toBeNull();
	expect(choose(readings({ newest: filled(145, 4855) }))!.feet).toBe(4855);
});

test('follows a fast but real rise', () => {
	// 7.4 ft in a week.
	const newest = Array.from({ length: 288 }, (_, i) => 4869 - (i * 7.4) / (7 * 96));

	expect(choose(readings({ newest }))!.feet).toBeCloseTo(4869, 1);
});

test('needs two days of readings', () => {
	expect(choose([])).toBeNull();
	expect(choose(readings({ count: 191 }))).toBeNull();
	expect(choose(readings({ count: 192 }))!.feet).toBe(4861.7);
});

test.each([100, 150])('refuses a value stuck for 20 hours in %i readings', (count) => {
	expect(choose(readings({ newest: filled(80, 4884), count }))).toBeNull();
});

test('takes three days of hourly readings only with a lower floor', () => {
	const hourly = readings({ count: 72, step: hour });

	expect(choose(hourly, { min_readings: 48 })!.feet).toBe(4861.7);
	expect(choose(hourly, { min_readings: 192 })).toBeNull();
	expect(choose(hourly.slice(25), { min_readings: 48 })).toBeNull();
});

test('needs 8 readings of a lake that asks for 4', () => {
	expect(choose(readings({ count: 7 }), { min_readings: 4 })).toBeNull();
	expect(choose(readings({ count: 8 }), { min_readings: 4 })!.feet).toBe(4861.7);
});

test('refuses a jump over the limit it is given', () => {
	const jump = (feet: number) => readings({ newest: filled(8, 4861.7 + feet) });

	expect(choose(jump(3.9))).toBeNull();
	expect(choose(jump(3.9), { max_jump_ft: 4 })!.feet).toBe(4865.6);
	expect(choose(jump(4.1), { max_jump_ft: 4 })).toBeNull();
});

test('needs the last 8 to be under 24 hours old', () => {
	// The eighth is 1 hour and 45 minutes older than the newest.
	const limit = 22 * hour + 15 * minute;

	expect(choose(readings({ age: limit }))).toBeNull();
	expect(choose(readings({ age: limit - 1 }))!.feet).toBe(4861.7);
});

test('ignores readings from the future, however many', () => {
	const ahead = Array.from({ length: 20 }, (_, i) => ({ time: noon + 1 + i * hour, feet: 4862 }));

	expect(choose([...readings(), ...ahead])).toMatchObject({
		time: noon - 20 * minute,
		feet: 4861.7,
	});
});

describe('with older readings', () => {
	const old = (count: number, age: number, feet = 4861.7) =>
		Array.from({ length: count }, (_, i) => ({ time: noon - age - i * minute, feet }));

	test('counts one exactly 3 days old, and none older', () => {
		const recent = readings({ count: 191 });

		expect(choose([...recent, ...old(1, 3 * day)])!.feet).toBe(4861.7);
		expect(choose([...recent, ...old(1, 3 * day + 1)])).toBeNull();
		expect(choose([...recent, ...old(90, 4 * day)])).toBeNull();
	});

	test('takes the middle of only the last 3 days', () => {
		// Counted, the old ones would make the new value the usual one.
		const recent = readings({ count: 192, newest: filled(8, 4866) });

		expect(choose([...recent, ...old(180, 3 * day + minute, 4866)])).toBeNull();
	});
});

describe('with two readings for one time', () => {
	const time = noon - 5 * minute;

	test('counts them once', () => {
		expect(choose(Array(192).fill({ time, feet: 4880 }))).toBeNull();
	});

	test('is not moved by a repeated spike', () => {
		expect(choose([...readings(), ...Array(4).fill({ time, feet: 4865 })])!.feet).toBe(4861.7);
	});

	test('keeps the last', () => {
		const all = readings({ newest: filled(8, 4862.5) });
		const corrected = all.map(({ time }) => ({ time, feet: 4861 }));

		expect(choose([...all, ...corrected])!.feet).toBe(4861);
	});

	test('lets an out-of-range correction replace its reading', () => {
		const good = { time, feet: 4861.7 };
		const bad = { time, feet: -999999 };
		const rest = readings({ count: 191 });

		expect(choose([...rest, good, bad])).toBeNull();
		expect(choose([...rest, bad, good])!.feet).toBe(4861.7);
	});
});

test('takes readings in any order', () => {
	const newestFirst = readings({ newest: filled(8, 4862.5) }).reverse();

	expect(choose(newestFirst)).toMatchObject({ time: noon - 20 * minute, feet: 4862.5 });
});
