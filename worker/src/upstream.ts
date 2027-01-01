import type { Source } from './lake';
import type { Reading } from './reading';

/** Neither key is required. Each raises how much its service lets us ask. */
export interface Keys {
	USGS_API_KEY?: string;
	DWR_API_KEY?: string;
}

const unreadable = 'answered with nothing that can be read as readings';

const userAgent = 'lakes-levels (+https://github.com/Rogue-Tinkerer-LLC/lakes)';

/** The service refuses a request that names none. The version is the one `parseUsace` reads. */
const usaceFormat = 'application/json;version=2';

/** The U.S. Geological Survey's readings of its gauge since the start of a day. */
export function usgsUrl(source: Source, since: number) {
	const query = new URLSearchParams({
		f: 'json',
		monitoring_location_id: source.station,
		parameter_code: source.parameter!,
		datetime: `${new Date(since * 1000).toISOString().slice(0, 10)}T00:00:00Z/..`,
		properties: 'time,value,unit_of_measure',
		skipGeometry: 'true',
		// More than 4 days hold, so that it all comes on one page.
		limit: '1000',
	});
	return `https://api.waterdata.usgs.gov/ogcapi/v1/collections/continuous/items?${query}`;
}

/** The State of Colorado's readings of a gauge since the start of a day. */
export function stateUrl(source: Source, since: number) {
	// The API takes the date in Colorado. An hour off in summer makes no difference here.
	const day = new Date((since - 7 * 3600) * 1000);
	const query = new URLSearchParams({
		format: 'json',
		abbrev: source.station,
		parameter: 'ELEV',
		startDate: `${day.getUTCMonth() + 1}/${day.getUTCDate()}/${day.getUTCFullYear()}`,
		fields: 'measDateTime,measValue,measUnit',
		// Colorado's own time otherwise, with no offset to say so.
		dateFormat: 'tSeparated',
	});
	return `https://dwr.state.co.us/Rest/GET/api/v2/telemetrystations/telemetrytimeseriesraw/?${query}`;
}

/** The Corps of Engineers' readings of a gauge from a time to now. */
export function usaceUrl(source: Source, since: number) {
	const query = new URLSearchParams({
		office: source.office!,
		name: source.station,
		unit: 'ft',
		begin: new Date(since * 1000).toISOString(),
		end: new Date().toISOString(),
	});
	return `https://cwms-data.usace.army.mil/cwms-data/timeseries?${query}`;
}

/** Every well-formed reading in a USGS response, in the order given. */
export function parseUsgs(body: string): Reading[] {
	return rows(body, 'features').flatMap((row) => {
		const { time, value, unit_of_measure } = Object(Object(row).properties);
		if (typeof value !== 'string' || value.trim() === '' || unit_of_measure !== 'ft') return [];
		return reading(time, Number(value));
	});
}

/** Every well-formed reading in a state response, in the order given. */
export function parseState(body: string): Reading[] {
	return rows(body, 'ResultList').flatMap((row) => {
		const { measDateTime, measValue, measUnit } = Object(row);
		if (typeof measUnit !== 'string' || measUnit.toLowerCase() !== 'ft') return [];
		return reading(measDateTime, measValue);
	});
}

/**
 * Every well-formed reading in a response of the Corps of Engineers, in the order given. The datum
 * offsets it comes with are left alone, since its values are in the survey's own datum already.
 */
export function parseUsace(body: string): Reading[] {
	if (Object(JSON.parse(body)).units !== 'ft') return [];
	return rows(body, 'values').flatMap((row) => {
		const [ms, feet] = Array.isArray(row) ? row : [];
		if (!Number.isFinite(ms) || !Number.isFinite(feet)) return [];
		return [{ time: Math.floor(ms / 1000), feet }];
	});
}

function rows(body: string, name: string): unknown[] {
	const list = Object(JSON.parse(body))[name];
	return Array.isArray(list) ? list : [];
}

function reading(time: unknown, feet: unknown): Reading[] {
	// A time with no offset could be in any zone.
	if (typeof time !== 'string' || !/T.*(Z|[+-]\d\d:\d\d)$/.test(time)) return [];
	const ms = Date.parse(time);
	if (Number.isNaN(ms) || !Number.isFinite(feet)) return [];
	// Parsing takes April 31 for May 1.
	if (new Date(time.slice(0, 10)).getUTCDate() !== Number(time.slice(8, 10))) return [];
	return [{ time: Math.floor(ms / 1000), feet: feet as number }];
}

/** To 0.001 ft, since adding leaves float residue. */
const raise = ({ time, feet }: Reading, zeroFt: number): Reading => ({
	time,
	feet: Math.round((feet + zeroFt) * 1000) / 1000,
});

/**
 * The source's readings since a time, as elevations, at least one, or what it did instead in plain
 * words. Those never quote an error, which could hold the address.
 */
export async function ask(
	source: Source,
	since: number,
	keys: Keys,
	timeoutMs: number,
): Promise<Reading[] | string> {
	const [url, parse, header, value] =
		source.kind === 'usgs'
			? ([usgsUrl(source, since), parseUsgs, 'X-Api-Key', keys.USGS_API_KEY] as const)
			: source.kind === 'state'
				? ([stateUrl(source, since), parseState, 'Token', keys.DWR_API_KEY] as const)
				: ([usaceUrl(source, since), parseUsace, 'Accept', usaceFormat] as const);
	try {
		const response = await fetch(url, {
			headers: { 'User-Agent': userAgent, ...(value && { [header]: value }) },
			// Followed, a redirect could carry the key to another host.
			redirect: 'manual',
			signal: AbortSignal.timeout(timeoutMs),
		});
		if (response.status !== 200) return `answered with HTTP status ${response.status}`;
		const readings = parse(await response.text());
		if (readings.length === 0) return unreadable;
		const { zero_ft } = source;
		return zero_ft === undefined ? readings : readings.map((one) => raise(one, zero_ft));
	} catch (error) {
		if (error instanceof SyntaxError) return unreadable;
		return Object(error).name === 'TimeoutError' ? 'took too long to answer' : 'gave no answer';
	}
}
