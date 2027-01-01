import { expect, test } from 'vitest';
import type { Lake } from '../src/lake';
import lakes from '../src/lakes';

const files = import.meta.glob<Lake & { format: number }>('../../assets/lakes/*/lake.json', {
	eager: true,
	import: 'default',
});

test('bundles every lake file (if not, run `npm run lakes`)', () => {
	expect(Object.keys(files).length).toBeGreaterThan(0);
	expect(lakes).toEqual(Object.values(files));
});

test.each(Object.entries(files))('can read %s', (path, lake) => {
	expect(lake.format).toBe(3);
	expect(path.split('/').at(-2)).toBe(lake.id);
	expect(lake.level_ft.min).toBeLessThan(lake.level_ft.max);
	expect(lake.level_max_age_hours).toBeGreaterThan(0);
	expect(lake.gauge.min_readings).toBeGreaterThan(0);
	expect(lake.gauge.max_jump_ft).toBeGreaterThan(0);
	expect(lake.gauge.sources).not.toHaveLength(0);
	for (const source of lake.gauge.sources) {
		expect(['usgs', 'state', 'usace']).toContain(source.kind);
		expect(source.station).toEqual(expect.any(String));
		if ('zero_ft' in source) expect(source.zero_ft).toEqual(expect.any(Number));
		if (source.kind === 'usgs') expect(source.parameter).toEqual(expect.any(String));
		if (source.kind === 'usace') expect(source.office).toEqual(expect.any(String));
	}
});
