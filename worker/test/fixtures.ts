import type { Lake } from '../src/lake';
import type { Reading } from '../src/reading';

export const minute = 60;
export const hour = 60 * minute;
export const day = 24 * hour;

export const at = (iso: string) => Date.parse(iso) / 1000;
export const iso = (time: number) => new Date(time * 1000).toISOString().replace('.000Z', 'Z');

export const noon = at('2027-06-01T12:00:00Z');

export const lake: Lake = {
	id: 'test-lake',
	level_ft: { min: 4751.4, max: 4898.7 },
	level_max_age_hours: 168,
	gauge: {
		min_readings: 192,
		max_jump_ft: 3,
		sources: [
			{ kind: 'usgs', station: 'USGS-07099350', parameter: '62614' },
			{ kind: 'state', station: 'PUERESCO' },
		],
	},
};

/** With the state's gauge alone. */
export const stateLake: Lake = {
	...lake,
	id: 'state-lake',
	gauge: { ...lake.gauge, sources: [{ kind: 'state', station: 'ANOTHER' }] },
};

/** With a gauge of the Corps of Engineers alone, read each hour. */
export const usaceLake: Lake = {
	id: 'usace-lake',
	level_ft: { min: 5900, max: 6101 },
	level_max_age_hours: 24,
	gauge: {
		min_readings: 48,
		max_jump_ft: 4,
		sources: [{ kind: 'usace', office: 'SPA', station: 'Navajo.Elev.Inst.1Hour.0.DCP-rev' }],
	},
};

/** Three days of readings every 15 minutes, newest first in `newest`, and all earlier ones at `rest`. */
export function readings({
	newest = [] as number[],
	rest = 4861.7,
	count = 288,
	age = 20 * minute,
	step = 15 * minute,
	now = noon,
} = {}): Reading[] {
	return Array.from({ length: count }, (_, i) => ({
		time: now - age - step * i,
		feet: newest[i] ?? rest,
	})).reverse();
}

export const filled = (count: number, feet: number) => Array<number>(count).fill(feet);

export const usgsBody = (readings: Reading[]) =>
	JSON.stringify({
		type: 'FeatureCollection',
		features: readings.map(({ time, feet }) => ({
			type: 'Feature',
			properties: { time: iso(time), value: `${feet}`, unit_of_measure: 'ft' },
		})),
	});

export const stateBody = (readings: Reading[]) =>
	JSON.stringify({
		ResultList: readings.map(({ time, feet }) => ({
			measDateTime: iso(time - 7 * hour).replace('Z', '-07:00'),
			measValue: feet,
			measUnit: 'ft',
		})),
	});

export const usaceBody = (readings: Reading[]) =>
	JSON.stringify({
		units: 'ft',
		values: readings.map(({ time, feet }) => [time * 1000, feet, 3]),
	});
