import { applyD1Migrations } from 'cloudflare:test';
import { env } from 'cloudflare:workers';
import { beforeEach } from 'vitest';

await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);

// The tests of a file share one database.
beforeEach(async () => {
	await env.DB.batch(
		['readings', 'sources', 'lakes'].map((t) => env.DB.prepare(`DELETE FROM ${t}`)),
	);
});
