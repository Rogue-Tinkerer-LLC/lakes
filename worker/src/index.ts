import lakes from './lakes';
import { type Env, levels } from './levels';

export default {
	async fetch(request, env, ctx) {
		if (new URL(request.url).pathname !== '/v1/levels') return new Response(null, { status: 404 });
		if (request.method !== 'GET') {
			return new Response(null, { status: 405, headers: { Allow: 'GET' } });
		}
		const answer = levels(env, lakes);
		// Finishes the attempt even when the caller hangs up, since the next is a while away.
		ctx.waitUntil(answer);
		const { body, maxAge } = await answer;
		const keep = maxAge === null ? 'no-store' : `public, max-age=${maxAge}`;
		return Response.json(body, { headers: { 'Cache-Control': keep } });
	},
} satisfies ExportedHandler<Env>;
