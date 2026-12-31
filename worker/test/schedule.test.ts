import { describe, expect, test } from 'vitest';
import type { Logged } from '../src/log';
import { defaultInterval, minInterval, nextAttempt } from '../src/schedule';
import { day, hour, minute, noon } from './fixtures';

const quarter = 15 * minute;

/**
 * The log of a gauge read every `spacing`, whose readings are there `delay` after their own time,
 * when it was asked at each of `asked`.
 */
function log(asked: number[], spacing: number, delay = 0): Logged[] {
	const rows: Logged[] = [];
	for (let time = noon - 3 * day; time <= asked.at(-1)!; time += spacing) {
		const seen = asked.find((moment) => moment >= time + delay);
		if (seen) rows.push({ time, feet: 4861.7, seen });
	}
	return rows;
}

describe('asked by callers who come a little after each time it gives', () => {
	function poll(spacing: number, delay: number, late: number) {
		const asked = [noon];
		while (asked.length < 60) {
			asked.push(nextAttempt(log(asked, spacing, delay), asked.at(-1)!) + late);
		}
		return {
			waits: asked.slice(1).map((time, i) => time - asked[i]),
			// The attempts that brought something new.
			useful: new Set(log(asked, spacing, delay).map(({ seen }) => seen)).size,
		};
	}

	test.each([
		['a 15-minute gauge', quarter],
		['an hourly gauge', hour],
		['a 2-hour gauge', 2 * hour],
	])('%s is asked at its own rate, and each time has something new', (_, spacing) => {
		const { waits, useful } = poll(spacing, 10 * minute, 20);

		expect(Math.min(...waits)).toBeGreaterThanOrEqual(spacing);
		expect(Math.max(...waits.slice(1))).toBeLessThanOrEqual(spacing + 2 * minute);
		expect(useful).toBe(60);
	});

	test('a 5-minute gauge is held at 15', () => {
		const { waits } = poll(5 * minute, 2 * minute, 0);

		expect(new Set(waits)).toEqual(new Set([minInterval]));
	});
});

test('expects the next reading as long after its time as the last was seen', () => {
	// At noon the 11:45 is there and the noon one is not, which is due by 12:15.
	expect(nextAttempt(log([noon], quarter, 10 * minute), noon)).toBe(noon + 16 * minute);
});

test('goes by the shortest delay of the last day', () => {
	const late = log([noon], hour).map((row) => ({ ...row, seen: row.time + 50 * minute }));
	expect(nextAttempt(late, noon)).toBe(noon + hour + 51 * minute);

	late.at(-5)!.seen -= 10 * minute;
	expect(nextAttempt(late, noon)).toBe(noon + hour + 41 * minute);

	// Older than a day.
	late.at(-26)!.seen -= 30 * minute;
	expect(nextAttempt(late, noon)).toBe(noon + hour + 41 * minute);
});

test.each([quarter, hour])('waits one more spacing of %i s when nothing new came', (spacing) => {
	const rows = log([noon], spacing);
	const now = nextAttempt(rows, noon);

	expect(nextAttempt(rows, now)).toBe(now + spacing);
});

test('is not thrown off by a gap in the data', () => {
	const rows = log([noon], quarter);
	const gap = rows.filter(({ time }) => time < noon - 9 * hour || time > noon - 5 * hour);

	expect(nextAttempt(gap, noon)).toBe(noon + 16 * minute);
});

test('counts a corrected reading once, from when it was first seen', () => {
	const rows = log([noon], quarter);
	const corrected = rows.flatMap((row) => [row, { ...row, seen: row.seen + hour }]);

	expect(nextAttempt(corrected, noon)).toBe(noon + 16 * minute);
});

test.each<[string, Logged[]]>([
	['an empty log', []],
	['7 readings', log([noon], quarter).slice(-7)],
	['readings over a day old', log([noon], quarter).filter(({ time }) => time < noon - day)],
	[
		'irregular times',
		log([noon], quarter).map((row, i) => ({ ...row, time: row.time - ((i * i) % 11) * 37 })),
	],
])('waits an hour with %s', (_, rows) => {
	expect(nextAttempt(rows, noon)).toBe(noon + defaultInterval);
});
