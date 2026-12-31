import { cloudflareTest, readD1Migrations } from '@cloudflare/vitest-plugin';
import { defineConfig } from 'vitest/config';

export default defineConfig(async () => ({
	plugins: [
		cloudflareTest({
			miniflare: {
				compatibilityDate: '2026-12-01',
				d1Databases: ['DB'],
				bindings: {
					TEST_MIGRATIONS: await readD1Migrations(new URL('migrations', import.meta.url).pathname),
				},
				// Nothing a test does can reach a real gauge.
				outboundService: () => {
					throw new Error('A test asked the network');
				},
			},
		}),
	],
	test: { setupFiles: ['./test/setup.ts'], restoreMocks: true, unstubGlobals: true },
}));
