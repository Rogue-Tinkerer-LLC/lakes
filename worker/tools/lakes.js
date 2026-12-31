// Writes src/lakes.ts, which bundles every lake's rules. Run it after adding a lake.
import { readdirSync, writeFileSync } from 'node:fs';

const ids = readdirSync(new URL('../../assets/lakes/', import.meta.url)).sort();
const lines = [
	'// Written by `npm run lakes`. Do not edit.',
	"import type { Lake } from './lake';",
	...ids.map((id, i) => `import lake${i} from '../../assets/lakes/${id}/lake.json';`),
	'',
	`export default [${ids.map((_, i) => `lake${i}`).join(', ')}] as Lake[];`,
	'',
];
writeFileSync(new URL('../src/lakes.ts', import.meta.url), lines.join('\n'));
