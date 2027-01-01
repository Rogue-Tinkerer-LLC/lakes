import type { Logged } from './log';

/** The least time between two attempts, whatever the spacing of the readings. */
export const minInterval = 15 * 60;

/** The wait while a gauge's own rate cannot be told, and after an attempt that gave no level. */
export const defaultInterval = 3600;

/** How long after a reading is expected to ask for it. */
const grace = 60;

const day = 24 * 3600;

/** The fewest readings in the last day to tell their spacing from. */
const minCount = 8;

/**
 * The widest span between an answer without a reading and the one with it that tells when the
 * reading came: one retry, and a caller who is a little late.
 */
const closeCall = minInterval + 5 * 60;

const gapsOf = (times: number[]) => times.slice(1).map((time, i) => time - times[i]);

/** The middle one of the gaps between some times in order. */
export function usualGap(times: number[]) {
	const gaps = gapsOf(times).sort((a, b) => a - b);
	return gaps[gaps.length >> 1];
}

/**
 * When to ask a gauge again after asking it now: when its next reading should be there. If that
 * time has passed, the reading is late, and it is looked for every `minInterval`. The log is in
 * the order of the readings' times.
 *
 * Readings come one spacing apart, and each is there some delay after its own time. The delay is
 * the shortest one seen in the last day, of the readings we were close to when they came. Any
 * other could have been there for hours. With none, it is taken as zero: that asks too early, and
 * so comes close.
 *
 * After a gauge has been behind and caught up, that delay is the lag it had. So the wait is never
 * longer than one spacing, which is all that can pass before a reading that is on time.
 */
export function nextAttempt(log: Logged[], now: number): number {
	const recent = log.filter(({ time }) => time > now - day);
	const times = [...new Set(recent.map(({ time }) => time))];
	if (times.length < minCount) return now + defaultInterval;

	const gaps = gapsOf(times);
	const spacing = usualGap(times);
	const regular = gaps.filter((gap) => gap === spacing).length > gaps.length / 2;
	if (!regular) return now + defaultInterval;

	const delays = recent
		.filter(
			// One dated in the future says nothing of when it came.
			({ time, seen, missing }) => time <= seen && missing !== null && seen - missing <= closeCall,
		)
		.map(({ time, seen }) => seen - time);
	const delay = delays.length > 0 ? Math.min(...delays) : 0;
	const expected = times[times.length - 1] + spacing + delay;
	return Math.max(Math.min(expected, now + spacing) + grace, now + minInterval);
}
