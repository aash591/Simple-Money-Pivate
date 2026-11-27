import type { Env } from "./env";

/** The largest attachment the app offers. Telegram bots take up to 50 MB. */
export const MAX_FILE = 30 * 1024 * 1024;
/** The file plus its form fields. */
export const MAX_FEEDBACK_BODY = MAX_FILE + 64 * 1024;
const MAX_TEXT = 8000;
/** Telegram's limit for one message. */
const TELEGRAM_TEXT = 4096;

const json = (body: unknown, status = 200) =>
	new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

async function telegram(env: Env, method: string, body: BodyInit): Promise<boolean> {
	try {
		const response = await fetch(`https://api.telegram.org/bot${env.TELEGRAM_BOT_TOKEN}/${method}`, { method: "POST", body });
		return response.ok;
	} catch {
		return false;
	}
}

/**
 * A user's issue report, passed on to the developer's Telegram channel as an
 * ordinary message, with the attachment as a document. The bot token is a
 * secret of this Worker, so it never ships inside the app.
 *
 * Form fields: `install` (32 hex), `appVersion`, `text`, and optionally `file`.
 */
export async function feedback(request: Request, env: Env): Promise<Response> {
	if (!env.TELEGRAM_BOT_TOKEN || !env.TELEGRAM_CHAT_ID) return json({ error: "not_configured" }, 503);
	if (Number(request.headers.get("Content-Length") ?? 0) > MAX_FEEDBACK_BODY) return json({ error: "too_large" }, 413);

	let form: FormData;
	try {
		form = await request.formData();
	} catch {
		return json({ error: "body" }, 400);
	}
	const text = String(form.get("text") ?? "").trim();
	const install = String(form.get("install") ?? "");
	const appVersion = String(form.get("appVersion") ?? "").slice(0, 40);
	const file = form.get("file");
	if (!text || text.length > MAX_TEXT) return json({ error: "text" }, 400);
	if (!/^[0-9a-f]{32}$/.test(install)) return json({ error: "install" }, 400);
	if (file !== null && typeof file === "string") return json({ error: "file" }, 400);
	if (file !== null && file.size > MAX_FILE) return json({ error: "too_large" }, 413);

	const message = `Issue report\nApp ${appVersion || "?"} · ${install.slice(0, 8)}\n\n${text}`;
	for (let at = 0; at < message.length; at += TELEGRAM_TEXT) {
		const part = new FormData();
		part.set("chat_id", env.TELEGRAM_CHAT_ID);
		part.set("text", message.slice(at, at + TELEGRAM_TEXT));
		if (!(await telegram(env, "sendMessage", part))) return json({ error: "delivery" }, 502);
	}
	if (file !== null) {
		const name = file.name || "attachment";
		const part = new FormData();
		part.set("chat_id", env.TELEGRAM_CHAT_ID);
		part.set("caption", `Attachment · ${name}`.slice(0, 1000));
		part.set("document", file, name);
		if (!(await telegram(env, "sendDocument", part))) return json({ error: "delivery" }, 502);
	}
	return json({ ok: true });
}
