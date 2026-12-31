// Writes src/lakes.ts, which bundles every lake's rules. Run it after adding a lake.
import { readdirSync, writeFileSync } from 'node:fs';

// In the order of the paths, not of the names, as the test that compares them has it.
const paths = readdirSync(new URL('../../assets/lakes/', import.meta.url))
	.map((id) => `../../assets/lakes/${id}/lake.json`)
	.sort();
const lines = [
	'// Written by `npm run lakes`. Do not edit.',
	"import type { Lake } from './lake';",
	...paths.map((path, i) => `import lake${i} from '${path}';`),
	'',
	`export default [${paths.map((_, i) => `lake${i}`).join(', ')}] as Lake[];`,
	'',
];
writeFileSync(new URL('../src/lakes.ts', import.meta.url), lines.join('\n'));
