import { canonicalJson, hmac, sha256 } from "./crypto";
import type { Env } from "./env";
import { loadSettings, type Settings } from "./settings";

export type Kind = "sms_rule" | "statement_layout";
export type Status = "waiting" | "live" | "rejected" | "hidden";
export const STATUSES: Status[] = ["waiting", "live", "hidden", "rejected"];

export interface RuleRow {
	hash: string;
	kind: Kind;
	key: string;
	payload: string;
	senders: string;
	status: Status;
	flags: string;
	installs: number;
	networks: number;
	reports: number;
	app_version: string | null;
	first_seen: number;
	last_seen: number;
	decided_at: number | null;
	decided_by: string | null;
}

const MAX_PAYLOAD = 16_384;
const MAX_ITEMS = 20;
const MAX_SENDERS = 50;
// The parser's canonical sender IDs (normalizeRuleSender): text, or digits only.
const TEXT_SENDER = /^[A-Z][A-Z0-9_ -]{2,30}$/;
const NUMERIC_SENDER = /^\d{3,15}$/;
const PHONE_NUMBER = /^\d{10,}$/;
const FIELDS = ["date", "time", "description", "amount", "debit", "credit", "direction", "reference", "account", "balance"];
const DATE_ORDERS = ["auto", "dayFirst", "monthFirst", "yearFirst", "excelSerial"];

/** A fix as a phone sent it, checked and in canonical form. */
interface Fix {
	kind: Kind;
	key: string;
	/** What phones get: { bankName, format } or { signature, mapping }. */
	payload: string;
	/** What makes two fixes the same one. */
	identity: string;
	senders: string[];
	/** Why a person should look before it goes live. */
	flags: string[];
}

const isObject = (v: unknown): v is Record<string, unknown> => !!v && typeof v === "object" && !Array.isArray(v);

/** `user.<bank>` in the app without the prefix: the same bank however it's capitalised. */
export const bankSlug = (name: string) =>
	name.toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "") || "bank";

const excerpt = (s: string) => (s.length > 40 ? `${s.slice(0, 40)}…` : s);

/** Notes for text that may belong to one person rather than to the bank. */
function personalText(text: string, where: string): string[] {
	const notes: string[] = [];
	if (/\d{3,}/.test(text)) notes.push(`${where} has a number: “${excerpt(text)}”`);
	if (/[\w.+-]+@[\w-]+/.test(text)) notes.push(`${where} has an email or UPI ID: “${excerpt(text)}”`);
	return notes;
}

/** Every string in a format except op names: the fixed text a rule looks for. */
function strings(value: unknown, key = ""): string[] {
	if (typeof value === "string") return key === "op" ? [] : [value];
	if (Array.isArray(value)) return value.flatMap((v) => strings(v));
	if (isObject(value)) return Object.entries(value).flatMap(([k, v]) => strings(v, k));
	return [];
}

function readSmsRule(p: Record<string, unknown>): Fix | string {
	const bankName = typeof p.bankName === "string" ? p.bankName.trim() : "";
	if (!bankName || bankName.length > 60) return "bankName";
	if (!Array.isArray(p.senders) || !p.senders.length || p.senders.length > MAX_ITEMS) return "senders";
	const senders = [...new Set(p.senders.map((s) => (typeof s === "string" ? s.trim().toUpperCase() : "")))].sort();
	if (senders.some((s) => !TEXT_SENDER.test(s) && !NUMERIC_SENDER.test(s))) return "senders";
	const format = p.format;
	if (!isObject(format)) return "format";
	const tokens = format.tokens;
	if (!Array.isArray(tokens) || !tokens.length || tokens.length > 200) return "format.tokens";
	const { id: _id, senders: _senders, ...rest } = format;
	// What the rule resolves a message to, as the phone saw it: only a category name, which
	// every user of the bank sees alike. Shown on the dashboard, never part of what makes
	// two fixes the same one.
	const category = isObject(p.resolved) && typeof p.resolved.category === "string" ? p.resolved.category.trim() : "";
	const resolved = /^[A-Za-z][A-Za-z &'/-]{1,38}$/.test(category) ? { category } : undefined;
	const payload = canonicalJson(resolved ? { bankName, format: rest, resolved } : { bankName, format: rest });
	if (payload.length > MAX_PAYLOAD) return "too_large";
	const key = bankSlug(bankName);
	const flags = [
		...senders.filter((s) => PHONE_NUMBER.test(s)).map((s) => `Sender ${s} looks like a phone number`),
		...new Set(strings(rest).flatMap((s) => personalText(s, "Fixed text"))),
	];
	return { kind: "sms_rule", key, payload, identity: canonicalJson({ bank: key, format: rest }), senders, flags };
}

function readStatementLayout(p: Record<string, unknown>): Fix | string {
	const signature = typeof p.signature === "string" ? p.signature : "";
	if (!signature || signature.length > 2000) return "signature";
	const cells = signature.split("|");
	if (cells.length < 2 || cells.length > 80) return "signature";
	const mapping = p.mapping;
	if (!isObject(mapping) || !isObject(mapping.columns)) return "mapping";
	const columns: Record<string, number> = {};
	const used = new Set<number>();
	for (const [field, column] of Object.entries(mapping.columns)) {
		if (!FIELDS.includes(field)) return `mapping.columns.${field}`;
		if (!Number.isInteger(column) || (column as number) < 0 || (column as number) >= cells.length) return `mapping.columns.${field}`;
		if (used.has(column as number)) return "mapping.columns";
		used.add(column as number);
		columns[field] = column as number;
	}
	if (!("date" in columns) || !("amount" in columns || "debit" in columns || "credit" in columns)) return "mapping.incomplete";
	const dateOrder = DATE_ORDERS.includes(mapping.dateOrder as string) ? (mapping.dateOrder as string) : "auto";
	const fallback = mapping.fallback === "credit" ? "credit" : "debit";
	const payload = canonicalJson({ signature, mapping: { columns, dateOrder, fallback } });
	if (payload.length > MAX_PAYLOAD) return "too_large";
	const flags = [...new Set(cells.flatMap((c) => personalText(c, "Header")))];
	return { kind: "statement_layout", key: signature, payload, identity: payload, senders: [], flags };
}

function readFix(item: unknown): Fix | string {
	if (!isObject(item) || !isObject(item.payload)) return "payload";
	if (item.kind === "sms_rule") return readSmsRule(item.payload);
	if (item.kind === "statement_layout") return readStatementLayout(item.payload);
	return "kind";
}

/** The /24 (IPv4) or /48 (IPv6) a phone is on: many phones on one network count once. */
function networkOf(ip: string): string {
	if (ip.includes(":")) return ip.split(":").slice(0, 3).join(":");
	return ip.split(".").slice(0, 3).join(".");
}

export async function audit(env: Env, action: string, hash: string | null, detail?: string) {
	await env.DB.prepare("INSERT INTO audit (at, action, hash, detail) VALUES (?, ?, ?, ?)")
		.bind(Date.now(), action, hash, detail ?? null)
		.run();
}

const getRule = (env: Env, hash: string) => env.DB.prepare("SELECT * FROM rules WHERE hash = ?").bind(hash).first<RuleRow>();

/** Takes fixes from a phone. Body: { install, appVersion, items: [{ kind, payload }] }. */
export async function submit(env: Env, body: unknown, ip: string) {
	if (!isObject(body) || typeof body.install !== "string" || !/^[a-f0-9]{32}$/.test(body.install)) return { error: "install" };
	if (!Array.isArray(body.items) || !body.items.length || body.items.length > MAX_ITEMS) return { error: "items" };
	const appVersion = typeof body.appVersion === "string" ? body.appVersion.slice(0, 20) : null;
	const settings = await loadSettings(env.DB);
	if (!settings.accepting) return { paused: true, results: [] };

	const install = await hmac(env.HASH_SALT, `install:${body.install}`);
	const network = await hmac(env.HASH_SALT, `network:${networkOf(ip)}`);
	const now = Date.now();
	let packChanged = false;
	const results: { hash?: string; status?: Status; error?: string }[] = [];

	for (const item of body.items) {
		const fix = readFix(item);
		if (typeof fix === "string") {
			results.push({ error: fix });
			continue;
		}
		const hash = await sha256(`${fix.kind}\n${fix.identity}`);
		let rule = await getRule(env, hash);
		if (!rule) {
			await env.DB.prepare(
				"INSERT INTO rules (hash, kind, key, payload, senders, flags, app_version, first_seen, last_seen) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (hash) DO NOTHING",
			)
				.bind(hash, fix.kind, fix.key, fix.payload, JSON.stringify(fix.senders), JSON.stringify(fix.flags), appVersion, now, now)
				.run();
			await audit(env, "received", hash, fix.flags.length ? `held: ${fix.flags.join("; ")}` : undefined);
		} else {
			// The same format from another sender ID: add the sender. A live rule never gains
			// a phone-number sender, and one on a waiting rule is flagged for review.
			const known: string[] = JSON.parse(rule.senders);
			const fresh = fix.senders.filter((s) => !known.includes(s) && !(rule!.status === "live" && PHONE_NUMBER.test(s)));
			const senders = [...known, ...fresh].slice(0, MAX_SENDERS);
			const flags: string[] = JSON.parse(rule.flags);
			for (const s of fresh) if (PHONE_NUMBER.test(s)) flags.push(`Sender ${s} looks like a phone number`);
			// A phone that knows the category fills it in for one sent without it.
			const old = JSON.parse(rule.payload);
			const sent = JSON.parse(fix.payload);
			const payload = sent.resolved && !old.resolved ? canonicalJson({ ...old, resolved: sent.resolved }) : rule.payload;
			await env.DB.prepare("UPDATE rules SET senders = ?, flags = ?, payload = ?, last_seen = ?, app_version = coalesce(?, app_version) WHERE hash = ?")
				.bind(JSON.stringify(senders), JSON.stringify(flags), payload, now, appVersion, hash)
				.run();
			if (rule.status === "live" && senders.length !== known.length) packChanged = true;
		}
		await env.DB.batch([
			env.DB.prepare("INSERT OR IGNORE INTO votes (hash, install, network, type, at) VALUES (?, ?, ?, 'submit', ?)").bind(hash, install, network, now),
			env.DB.prepare(
				"UPDATE rules SET installs = (SELECT count(*) FROM votes WHERE hash = ?1 AND type = 'submit'), networks = (SELECT count(DISTINCT network) FROM votes WHERE hash = ?1 AND type = 'submit') WHERE hash = ?1",
			).bind(hash),
		]);
		if (await autoPublish(env, settings, hash)) packChanged = true;
		rule = await getRule(env, hash);
		results.push({ hash, status: rule!.status });
	}
	if (packChanged) await buildPack(env);
	return { results };
}

/** Publishes a waiting, unflagged fix once enough networks sent it, if Settings allow. */
async function autoPublish(env: Env, settings: Settings, hash: string): Promise<boolean> {
	const rule = await getRule(env, hash);
	if (!rule || rule.status !== "waiting" || JSON.parse(rule.flags).length) return false;
	const sms = rule.kind === "sms_rule";
	if (!(sms ? settings.sms_auto : settings.statement_auto)) return false;
	if (rule.networks < (sms ? settings.sms_min_networks : settings.statement_min_networks)) return false;
	if (!sms) {
		// Two layouts for the same columns disagree; one of them is wrong.
		const other = await env.DB.prepare("SELECT hash FROM rules WHERE kind = 'statement_layout' AND key = ? AND status = 'live' AND hash != ?")
			.bind(rule.key, hash)
			.first<string>("hash");
		if (other) {
			await env.DB.prepare("UPDATE rules SET flags = ? WHERE hash = ?")
				.bind(JSON.stringify(["Another live layout has the same columns"]), hash)
				.run();
			await audit(env, "held", hash, "same columns as a live layout");
			return false;
		}
	}
	await env.DB.prepare("UPDATE rules SET status = 'live', decided_at = ?, decided_by = 'auto' WHERE hash = ?").bind(Date.now(), hash).run();
	await audit(env, "published", hash, `auto: ${rule.networks} networks, ${rule.installs} phones`);
	return true;
}

/** Runs the publish rules over every waiting fix, after Settings change. Returns how many went live. */
export async function publishWaiting(env: Env): Promise<number> {
	const settings = await loadSettings(env.DB);
	const { results } = await env.DB.prepare("SELECT hash FROM rules WHERE status = 'waiting' AND flags = '[]' ORDER BY networks DESC LIMIT 500").all<{
		hash: string;
	}>();
	let published = 0;
	for (const { hash } of results) if (await autoPublish(env, settings, hash)) published++;
	if (published) await buildPack(env);
	return published;
}

/** A phone saying a live fix read its messages wrong. Body: { install, hash }. */
export async function report(env: Env, body: unknown, ip: string) {
	if (!isObject(body) || typeof body.install !== "string" || !/^[a-f0-9]{32}$/.test(body.install)) return { error: "install" };
	if (typeof body.hash !== "string" || !/^[a-f0-9]{64}$/.test(body.hash)) return { error: "hash" };
	const rule = await getRule(env, body.hash);
	if (!rule || rule.status !== "live") return { ok: true };
	const install = await hmac(env.HASH_SALT, `install:${body.install}`);
	const network = await hmac(env.HASH_SALT, `network:${networkOf(ip)}`);
	await env.DB.batch([
		env.DB.prepare("INSERT OR IGNORE INTO votes (hash, install, network, type, at) VALUES (?, ?, ?, 'report', ?)").bind(rule.hash, install, network, Date.now()),
		env.DB.prepare("UPDATE rules SET reports = (SELECT count(*) FROM votes WHERE hash = ?1 AND type = 'report') WHERE hash = ?1").bind(rule.hash),
	]);
	const { reports, installs } = (await getRule(env, rule.hash))!;
	const settings = await loadSettings(env.DB);
	if (settings.hide_min_reports > 0 && reports >= settings.hide_min_reports && reports * 100 >= settings.hide_report_percent * installs) {
		await env.DB.prepare("UPDATE rules SET status = 'hidden', decided_at = ?, decided_by = 'auto' WHERE hash = ?").bind(Date.now(), rule.hash).run();
		await audit(env, "hidden", rule.hash, `auto: ${reports} reports from ${installs} phones`);
		await buildPack(env);
	}
	return { ok: true };
}

export type Action = "approve" | "reject" | "hide" | "restore" | "delete";

/** What you decide on the dashboard. Returns an error message, or null. */
export async function decide(env: Env, hash: string, action: Action): Promise<string | null> {
	const rule = await getRule(env, hash);
	if (!rule) return "That fix is gone.";
	const now = Date.now();
	const set = (status: Status) =>
		env.DB.prepare("UPDATE rules SET status = ?, decided_at = ?, decided_by = 'you' WHERE hash = ?").bind(status, now, hash);
	switch (action) {
		case "approve": {
			if (rule.status === "live") return null;
			const writes = [set("live")];
			if (rule.kind === "statement_layout") {
				// Only one layout per set of columns: this one replaces any other.
				writes.push(
					env.DB.prepare(
						"UPDATE rules SET status = 'hidden', decided_at = ?, decided_by = 'you' WHERE kind = 'statement_layout' AND key = ? AND status = 'live' AND hash != ?",
					).bind(now, rule.key, hash),
				);
			}
			await env.DB.batch(writes);
			break;
		}
		case "reject":
			await set("rejected").run();
			break;
		case "hide":
			if (rule.status !== "live") return "Only a live fix can be hidden.";
			await set("hidden").run();
			break;
		case "restore":
			// Back to live with a clean slate: old reports would hide it again at once.
			if (rule.status !== "hidden") return "Only a hidden fix can be restored.";
			await env.DB.batch([
				set("live"),
				env.DB.prepare("DELETE FROM votes WHERE hash = ? AND type = 'report'").bind(hash),
				env.DB.prepare("UPDATE rules SET reports = 0 WHERE hash = ?").bind(hash),
			]);
			break;
		case "delete":
			if (rule.status !== "rejected") return "Reject it first.";
			await env.DB.batch([
				env.DB.prepare("DELETE FROM votes WHERE hash = ?").bind(hash),
				env.DB.prepare("DELETE FROM rules WHERE hash = ?").bind(hash),
			]);
			break;
	}
	await audit(env, { approve: "published", reject: "rejected", hide: "hidden", restore: "restored", delete: "deleted" }[action], hash, "by you");
	if (rule.status === "live" || action === "approve" || action === "restore") await buildPack(env);
	return null;
}

/** Writes the file phones download: every live fix. */
export async function buildPack(env: Env) {
	const { results } = await env.DB.prepare("SELECT hash, kind, payload, senders FROM rules WHERE status = 'live' ORDER BY kind, key, first_seen").all<
		Pick<RuleRow, "hash" | "kind" | "payload" | "senders">
	>();
	const version = ((await env.DB.prepare("SELECT version FROM pack WHERE id = 1").first<number>("version")) ?? 0) + 1;
	const sms = [];
	const statements = [];
	for (const r of results) {
		const payload = JSON.parse(r.payload);
		if (r.kind === "sms_rule") sms.push({ hash: r.hash, bankName: payload.bankName, senders: JSON.parse(r.senders), format: payload.format });
		else statements.push({ hash: r.hash, signature: payload.signature, mapping: payload.mapping });
	}
	const builtAt = Date.now();
	const body = JSON.stringify({ version, builtAt, sms, statements });
	await env.DB.prepare(
		"INSERT INTO pack (id, version, etag, body, built_at) VALUES (1, ?1, ?2, ?3, ?4) ON CONFLICT (id) DO UPDATE SET version = ?1, etag = ?2, body = ?3, built_at = ?4",
	)
		.bind(version, `"v${version}"`, body, builtAt)
		.run();
}
