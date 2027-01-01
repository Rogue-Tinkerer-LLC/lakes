import type { Lake } from './lake';
import type { Reading } from './reading';

/**
 * How far back to count. Faults have lasted almost a day, so a shorter history could be mostly
 * fault.
 */
export const history = 3 * 24 * 3600;

const recentCount = 8;
/** The fewest of them to take a level from, when the others are missing or out of range. */
const minRecent = 5;
const maxRecentAge = 24 * 3600;

/** A water level, and the readings it is the median of. */
export interface Level extends Reading {
	from: Reading[];
}

/**
 * The water level from the newest readings of one source, dated by the newest usable one, or null
 * when they cannot be trusted. At least 5 of the last 8 that were due must be there and in range.
 * Of two readings for one time, the later in the list counts.
 *
 * Either feed can carry lone spikes, and also hold a wrong value for most of a day. The median of
 * the newest readings settles the first. Comparing it with the median of the whole history catches
 * the second.
 */
export function chooseLevel(readings: Reading[], lake: Lake, now: number): Level | null {
	const { min_readings, max_jump_ft } = lake.gauge;
	const usable = current(readings, now).filter((reading) => inRange(reading, lake));
	// The lake can ask for more than the newest few, but never for fewer.
	if (usable.length < Math.max(min_readings, recentCount)) return null;
	const recent = fresh(readings, lake, now);
	if (recent.length < minRecent) return null;
	if (now - recent[0].time >= maxRecentAge) return null;
	const feet = median(recent);
	if (Math.abs(feet - median(usable)) > max_jump_ft) return null;
	return { time: recent[recent.length - 1].time, feet, from: recent };
}

/**
 * The usable ones of the last 8 readings that were due. None from further back takes the place of
 * one that is missing or out of range: after a gap it can be from when the water was higher.
 */
function fresh(readings: Reading[], lake: Lake, now: number) {
	const all = current(readings, now);
	const last = all.at(-1)?.time ?? now;
	// Nor one older than a level may be, however slowly the gauge reports.
	const span = Math.min((recentCount - 0.5) * spacing(all), lake.level_max_age_hours * 3600);
	return run(all)
		.slice(-recentCount)
		.filter((reading) => last - reading.time < span && inRange(reading, lake));
}

/**
 * How far apart the gauge's readings are now: the second shortest of the newest 4 gaps. One that is
 * not its own, such as an outage or two stamps a minute apart, does not change it, and a gauge
 * that changes its pace is followed after 3.
 */
function spacing(all: Reading[]) {
	const newest = all.slice(-minRecent);
	const gaps = newest.slice(1).map(({ time }, i) => time - newest[i].time);
	return gaps.sort((a, b) => a - b)[1];
}

/** The newest readings, back to the last time that more than 3 in a row were missing. */
function run(all: Reading[]) {
	const most = (recentCount - minRecent + 1.5) * spacing(all);
	const start = all.findLastIndex(({ time }, i) => i > 0 && time - all[i - 1].time > most);
	return all.slice(Math.max(start, 0));
}

/**
 * Whether the water has fallen since a level was taken, by the few readings there are after a gap.
 * It has if they are under all that the level was taken from. One too far off is a fault.
 */
export function hasFallen(held: Level, readings: Reading[], lake: Lake, now: number) {
	if (fresh(readings, lake, now).length >= minRecent) return false;
	const since = current(readings, now)
		.filter(({ time }) => time > held.time)
		.slice(-recentCount)
		.filter(({ feet }) => Math.abs(feet - held.feet) <= lake.gauge.max_jump_ft);
	return since.length > 0 && median(since) < Math.min(...held.from.map(({ feet }) => feet));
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

const inRange = ({ feet }: Reading, { level_ft: { min, max } }: Lake) => feet >= min && feet <= max;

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
