import type { Logged } from './log';

/** No gauge is asked more often than this, whatever the spacing of its readings. */
export const minInterval = 15 * 60;

/** The wait while a gauge's own rate cannot be told, and after an attempt that gave no level. */
export const defaultInterval = 3600;

/** How long after a reading is expected to ask for it. */
const grace = 60;

const day = 24 * 3600;

/** The fewest readings in the last day to tell their spacing from. */
const minCount = 8;

/**
 * When to ask a gauge again after asking it now: when its next reading should be there, and never
 * sooner than one spacing from now. The log is in the order of the readings' times.
 *
 * Readings come one spacing apart, and each is there some delay after its own time. The shortest
 * delay seen in the last day is the closest to the real one, since we look only now and then.
 */
export function nextAttempt(log: Logged[], now: number): number {
	const recent = log.filter(({ time }) => time > now - day);
	const times = [...new Set(recent.map(({ time }) => time))];
	if (times.length < minCount) return now + defaultInterval;

	const gaps = times.slice(1).map((time, i) => time - times[i]);
	gaps.sort((a, b) => a - b);
	const spacing = gaps[gaps.length >> 1];
	const regular = gaps.filter((gap) => gap === spacing).length > gaps.length / 2;
	if (!regular) return now + defaultInterval;

	const delay = Math.min(...recent.map(({ time, seen }) => seen - time));
	const expected = times[times.length - 1] + spacing + delay + grace;
	return Math.max(expected, now + Math.max(spacing, minInterval));
}
