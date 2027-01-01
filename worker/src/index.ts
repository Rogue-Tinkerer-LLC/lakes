import lakes from './lakes';
import { type Env, levels } from './levels';

export default {
	async fetch(request, env, ctx) {
		if (new URL(request.url).pathname !== '/v1/levels') return new Response(null, { status: 404 });
		if (request.method !== 'GET') {
			return new Response(null, { status: 405, headers: { Allow: 'GET' } });
		}
		const { body, complete, maxAge } = await refresh(env, ctx);
		// The app drops the level of a lake that has none in a 200, and keeps it after anything else.
		if (!complete) {
			return new Response(null, { status: 503, headers: { 'Cache-Control': 'no-store' } });
		}
		const keep = maxAge === null ? 'no-store' : `public, max-age=${maxAge}`;
		return Response.json(body, { headers: { 'Cache-Control': keep } });
	},

	/** Keeps the log going, and the notices, when nobody calls. */
	async scheduled(_controller, env, ctx) {
		await refresh(env, ctx);
	},
} satisfies ExportedHandler<Env>;

function refresh(env: Env, ctx: ExecutionContext) {
	const answer = levels(env, lakes);
	// Finishes the attempts even when the caller is gone, since the next are a while away.
	ctx.waitUntil(answer.then(({ attempts }) => attempts));
	return answer;
}
