import type { Lake } from './lake';
import type { Reading } from './reading';

/** The gauge's newest reading, if it has one not dated in the future. */
export function newestReading(readings: Reading[], now: number) {
	// Of two for one time, the later in the answer may be the correction. Sorting keeps it last.
	return readings
		.filter(({ time }) => time <= now)
		.sort((a, b) => a.time - b.time)
		.at(-1);
}

/** Whether the lake's map has ground to draw at this level. */
export const isInRange = (feet: number, { level_ft }: Lake) =>
	feet >= level_ft.min && feet <= level_ft.max;
