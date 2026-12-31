import { expect, test } from 'vitest';
import type { Logged } from '../src/log';
import { defaultInterval, minInterval, nextAttempt } from '../src/schedule';
import { day, hour, minute, noon } from './fixtures';

const quarter = 15 * minute;

/** The log after one answer at noon, which had 3 days of readings up to `last`. */
function log(spacing: number, last = noon): Logged[] {
	const count = (3 * day) / spacing;
	return Array.from({ length: count }, (_, i) => ({
		time: last - (count - 1 - i) * spacing,
		feet: 4861.7,
		seen: noon,
		missing: null,
	}));
}

/** The log with a reading that was there at one time, and not yet some time before. */
const came = (rows: Logged[], back: number, delay: number, before: number) =>
	rows.with(-1 - back, {
		...rows.at(-1 - back)!,
		seen: rows.at(-1 - back)!.time + delay,
		missing: rows.at(-1 - back)!.time + delay - before,
	});

test('expects the next reading at once when no delay is known', () => {
	expect(nextAttempt(log(hour, noon - 20 * minute), noon)).toBe(noon + 41 * minute);
});

test('expects it after the shortest delay of the last day', () => {
	const now = noon + 20 * minute;
	const one = came(log(hour), 3, 20 * minute, quarter);
	expect(nextAttempt(one, now)).toBe(noon + hour + 21 * minute);

	const two = came(one, 5, 10 * minute, quarter);
	expect(nextAttempt(two, now)).toBe(noon + hour + 11 * minute);

	const old = came(two, 24, 2 * minute, quarter);
	expect(nextAttempt(old, now)).toBe(noon + hour + 11 * minute);
});

test('learns no delay from a reading that may have been there for long', () => {
	expect(nextAttempt(came(log(hour), 3, 50 * minute, hour), noon)).toBe(noon + 61 * minute);
});

test.each([3 * hour, 14 * hour])(
	'waits no longer than the spacing after a gauge that was %i s behind catches up',
	(lag) => {
		const behind = came(log(hour), 3, lag, quarter);
		expect(nextAttempt(behind, noon)).toBe(noon + 61 * minute);
	},
);

test('keeps the delay of a gauge that is always over one spacing behind', () => {
	const late = came(log(hour, noon - 100 * minute), 0, 100 * minute, quarter);
	expect(nextAttempt(late, noon + quarter)).toBe(noon + 61 * minute);
});

test.each([5 * minute, quarter, hour])(
	'looks for a late reading every 15 minutes, with a spacing of %i s',
	(spacing) => {
		expect(nextAttempt(log(spacing, noon - spacing - minute), noon)).toBe(noon + minInterval);
	},
);

test('never asks a 5-minute gauge more than every 15', () => {
	expect(nextAttempt(log(5 * minute), noon)).toBe(noon + minInterval);
});

test('is not thrown off by a gap in the data', () => {
	const gap = log(quarter).filter(({ time }) => time < noon - 9 * hour || time > noon - 5 * hour);

	expect(nextAttempt(gap, noon)).toBe(noon + 16 * minute);
});

test('counts a corrected reading once', () => {
	const corrected = log(quarter).flatMap((row) => [row, { ...row, feet: 4861 }]);

	expect(nextAttempt(corrected, noon)).toBe(noon + 16 * minute);
});

test.each<[string, Logged[]]>([
	['an empty log', []],
	['7 readings', log(quarter).slice(-7)],
	['readings over a day old', log(quarter).filter(({ time }) => time < noon - day)],
	[
		'irregular times',
		log(quarter).map((row, i) => ({ ...row, time: row.time - ((i * i) % 11) * 37 })),
	],
])('waits an hour with %s', (_, rows) => {
	expect(nextAttempt(rows, noon)).toBe(noon + defaultInterval);
});
