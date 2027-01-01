/** One service's record of a lake's level. */
export interface Source {
	kind: 'usgs' | 'state' | 'usace';
	station: string;
	/** The USGS code for the lake's elevation in the survey's own datum. */
	parameter?: string;
	/** The Corps of Engineers' code for the office that keeps the gauge. */
	office?: string;
	/**
	 * The elevation of the gauge's zero, in the survey's own datum, when it reads its height over that.
	 * Without one, it reads elevations.
	 */
	zero_ft?: number;
}

/**
 * What the database calls a gauge, in the columns named `station`: all that tells it from the others
 * of its kind. The zero is part of it, so that a corrected one never mixes with the old.
 */
export const gaugeId = ({ office, station, parameter, zero_ft }: Source) =>
	[office, station, parameter, zero_ft].filter(Boolean).join('/');

/** The parts of a `lake.json` that decide its level. */
export interface Lake {
	id: string;
	level_ft: { min: number; max: number };
	/** How long a level is good for. */
	level_max_age_hours: number;
	gauge: {
		/** The fewest readings in the last 3 days to take a level from. */
		min_readings: number;
		/** The most the lake moves in 3 days. */
		max_jump_ft: number;
		/** First choice first. */
		sources: Source[];
	};
}
