import { dashboard } from "./dashboard";
import type { Env } from "./env";
import { feedback } from "./feedback";
import { buildPack, report, submit } from "./rules";
import { smsReports } from "./sms_reports";

const MAX_BODY = 256 * 1024;

const json = (body: unknown, status = 200, headers: Record<string, string> = {}) =>
	new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", ...headers } });

const clientIp = (request: Request) => request.headers.get("CF-Connecting-IP") ?? "local";

async function readJson(request: Request): Promise<unknown> {
	if (Number(request.headers.get("Content-Length") ?? 0) > MAX_BODY) return undefined;
	const text = await request.text();
	if (text.length > MAX_BODY) return undefined;
	try {
		return JSON.parse(text);
	} catch {
		return undefined;
	}
}

/** Every live fix, for phones. They send If-None-Match, so most checks are a 304. */
async function pack(request: Request, env: Env): Promise<Response> {
	const etag = await env.DB.prepare("SELECT etag FROM pack WHERE id = 1").first<string>("etag");
	if (!etag) await buildPack(env);
	// Cloudflare weakens the tag (W/"v3") when it compresses the pack, and phones send that back.
	else if (request.headers.get("If-None-Match")?.replace(/^W\//, "") === etag) return new Response(null, { status: 304, headers: { ETag: etag } });
	const row = (await env.DB.prepare("SELECT etag, body FROM pack WHERE id = 1").first<{ etag: string; body: string }>())!;
	return new Response(row.body, {
		headers: { "Content-Type": "application/json", ETag: row.etag, "Cache-Control": "public, max-age=3600" },
	});
}

export default {
	async fetch(request: Request, env: Env): Promise<Response> {
		const url = new URL(request.url);
		const path = url.pathname;
		const ip = clientIp(request);

		if (path === "/v1/pack" && request.method === "GET") return pack(request, env);

		if ((path === "/v1/submit" || path === "/v1/report") && request.method === "POST") {
			if (!(await env.SUBMIT_LIMIT.limit({ key: ip })).success) return json({ error: "rate_limited" }, 429);
			const body = await readJson(request);
			if (body === undefined) return json({ error: "body" }, 400);
			const result = path === "/v1/submit" ? await submit(env, body, ip) : await report(env, body, ip);
			return json(result, "error" in result ? 400 : 200);
		}

		if (path === "/v1/sms-reports" && request.method === "POST") {
			if (!(await env.SUBMIT_LIMIT.limit({ key: ip })).success) return json({ error: "rate_limited" }, 429);
			const body = await readJson(request);
			if (body === undefined) return json({ error: "body" }, 400);
			const result = await smsReports(env, body);
			return json(result, "error" in result ? 400 : 200);
		}

		if (path === "/v1/feedback" && request.method === "POST") {
			if (!(await env.FEEDBACK_LIMIT.limit({ key: ip })).success) return json({ error: "rate_limited" }, 429);
			return feedback(request, env);
		}

		if (path === "/admin" || path.startsWith("/admin/")) return dashboard(request, env, ip);

		if (path === "/") return new Response("SimpleMoney community fixes: SMS formats and statement layouts, plus messages users chose to report.\n");
		return new Response("Not found", { status: 404 });
	},
};
