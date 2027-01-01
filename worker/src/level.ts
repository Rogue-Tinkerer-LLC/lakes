import type { Lake } from './lake';
import type { Reading } from './reading';

/**
 * How far back to count. Faults have lasted almost a day, so a shorter history could be mostly
 * fault.
 */
export const history = 3 * 24 * 3600;

const recentCount = 8;
const maxRecentAge = 24 * 3600;

/** A water level, and the readings it is the median of. */
export interface Level extends Reading {
	from: Reading[];
}

/**
 * The water level from the newest readings of one source, dated by the newest usable one, or null
 * when they cannot be trusted. Of two readings for one time, the later in the list counts.
 *
 * Either feed can carry lone spikes, and also hold a wrong value for most of a day. The median of
 * the newest readings settles the first. Comparing it with the median of the whole history catches
 * the second.
 */
export function chooseLevel(readings: Reading[], lake: Lake, now: number): Level | null {
	// Without the newest ones, the level would be from before the water left the range.
	if (isOutside(readings, lake, now)) return null;
	const { min, max } = lake.level_ft;
	const { min_readings, max_jump_ft } = lake.gauge;
	const usable = current(readings, now).filter(({ feet }) => feet >= min && feet <= max);
	// The lake can ask for more than the newest few, but never for fewer.
	if (usable.length < Math.max(min_readings, recentCount)) return null;
	const recent = usable.slice(-recentCount);
	if (now - recent[0].time >= maxRecentAge) return null;
	const feet = median(recent);
	if (Math.abs(feet - median(usable)) > max_jump_ft) return null;
	return { time: recent[recentCount - 1].time, feet, from: recent };
}

/**
 * Whether the newest readings of one source, taken together, are outside the lake's range. Fewer
 * than a level is taken from do not tell.
 */
export function isOutside(readings: Reading[], lake: Lake, now: number) {
	const newest = current(readings, now).slice(-recentCount);
	if (newest.length < recentCount) return false;
	const feet = median(newest);
	return feet < lake.level_ft.min || feet > lake.level_ft.max;
}

/** The readings that count by their time, in its order. */
function current(readings: Reading[], now: number) {
	// The last one for a time replaces the others before any is judged, as it may be their correction.
	const byTime = new Map(readings.map((reading) => [reading.time, reading]));
	return [...byTime.values()]
		.filter(({ time }) => time <= now && time >= now - history)
		.sort((a, b) => a.time - b.time);
}

/**
 * Whether a level taken from some readings still stands by its gauge's answer since a time: all of
 * them are in it, and no correction has made them lower. Those from before that time cannot be.
 */
export function stands(from: Reading[], answer: Reading[], since: number) {
	const byTime = new Map(answer.map((reading) => [reading.time, reading]));
	const due = from.filter(({ time }) => time >= since);
	const given = due.flatMap(({ time }) => byTime.get(time) ?? []);
	return given.length === due.length && (due.length === 0 || median(given) >= median(due));
}

/** To 0.001 ft. */
function median(readings: Reading[]) {
	const values = readings.map(({ feet }) => feet).sort((a, b) => a - b);
	const middle = values.length >> 1;
	const value = values.length % 2 ? values[middle] : (values[middle - 1] + values[middle]) / 2;
	// Averaging leaves float residue, enough to round a depth down a whole foot.
	return Math.round(value * 1000) / 1000;
}
