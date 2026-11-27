import { hmac, sha256 } from "./crypto";
import type { Env } from "./env";

const MAX_MESSAGES = 50;
const MAX_BODY = 2000;
/** Reports older than this are dropped each time a new one arrives. */
const KEEP_MS = 180 * 24 * 60 * 60 * 1000;

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);
const text = (v: unknown, max: number) => (typeof v === "string" && v.trim() ? v.slice(0, max) : null);

export interface SmsReportRow {
	id: string;
	at: number;
	phone: string;
	app_version: string | null;
	sender: string;
	body: string;
	received_at: number | null;
	kind: string | null;
	reason: string | null;
	parsed: string | null;
	note: string | null;
	contact: string | null;
	/** The bank or app the message is from, as the app knew it or the user typed it. */
	bank: string | null;
	/** ISO 3166 code, e.g. IN. */
	country: string | null;
	/** The shared fix that read it, when reported from Shared fixes. */
	fix: string | null;
}

/**
 * Messages a user chose to report, kept readable for the dashboard.
 * Body: { install, appVersion, note?, contact?, messages: [{ address, body, dateMs, kind, reason, parsed?, bank?, country?, fix? }] }.
 */
export async function smsReports(env: Env, body: unknown) {
	if (!isObject(body) || typeof body.install !== "string" || !/^[a-f0-9]{32}$/.test(body.install)) return { error: "install" };
	if (!Array.isArray(body.messages) || body.messages.length === 0 || body.messages.length > MAX_MESSAGES) return { error: "messages" };

	const now = Date.now();
	const phone = (await hmac(env.HASH_SALT, `install:${body.install}`)).slice(0, 12);
	const appVersion = text(body.appVersion, 40);
	const note = text(body.note, 1000);
	const contact = text(body.contact, 100);

	const writes: D1PreparedStatement[] = [];
	for (const item of body.messages) {
		if (!isObject(item)) continue;
		const sender = text(item.address, 100);
		const message = text(item.body, MAX_BODY);
		if (!sender || !message) continue;
		const dateMs = typeof item.dateMs === "number" && Number.isFinite(item.dateMs) ? Math.trunc(item.dateMs) : null;
		const kind = ["missed", "detected", "other"].includes(String(item.kind)) ? String(item.kind) : null;
		const parsed = isObject(item.parsed) ? JSON.stringify(item.parsed).slice(0, 4000) : null;
		const id = await sha256(JSON.stringify([sender, dateMs, message]));
		const bank = text(item.bank, 60)?.trim() ?? null;
		const country = typeof item.country === "string" && /^[A-Z]{2}$/.test(item.country) ? item.country : null;
		const fix = typeof item.fix === "string" && /^[a-f0-9]{64}$/.test(item.fix) ? item.fix : null;
		writes.push(
			env.DB.prepare(
				"INSERT OR IGNORE INTO sms_reports (id, at, phone, app_version, sender, body, received_at, kind, reason, parsed, note, contact, bank, country, fix) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
			).bind(id, now, phone, appVersion, sender, message, dateMs, kind, text(item.reason, 300), parsed, note, contact, bank, country, fix),
		);
	}
	if (writes.length === 0) return { error: "messages" };
	writes.push(env.DB.prepare("DELETE FROM sms_reports WHERE at < ?").bind(now - KEEP_MS));
	await env.DB.batch(writes);
	return { ok: true };
}
