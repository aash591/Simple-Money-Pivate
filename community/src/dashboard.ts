import { isSetUp, isSignedIn, signedOutCookie, signIn, signOutEverywhere } from "./auth";
import type { Env } from "./env";
import { audit, decide, publishWaiting, STATUSES, type Action, type Kind, type RuleRow, type Status } from "./rules";
import { loadSettings, saveSettings, SETTINGS, type SettingName } from "./settings";
import type { SmsReportRow } from "./sms_reports";

const escape = (s: string) =>
	s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

const when = (ms: number | null) =>
	ms ? new Date(ms).toLocaleString("en-IN", { timeZone: "Asia/Kolkata", dateStyle: "medium", timeStyle: "short" }) : "—";

const STATUS_LABEL: Record<Status, string> = { waiting: "Waiting", live: "Live", hidden: "Hidden", rejected: "Rejected" };
const KIND_LABEL: Record<Kind, string> = { sms_rule: "SMS", statement_layout: "Statement" };
const FIELD_LABEL: Record<string, string> = {
	date: "Date",
	time: "Time",
	description: "Description",
	amount: "Amount",
	debit: "Money out",
	credit: "Money in",
	direction: "Dr/Cr",
	reference: "Reference",
	account: "Account",
	balance: "Balance",
};

/** No scripts, no framing, nothing cached: the pages work as plain forms. */
const HEADERS = {
	"Content-Type": "text/html; charset=utf-8",
	"Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
	"X-Content-Type-Options": "nosniff",
	// Not no-referrer: with it, browsers send "Origin: null" on this site's own form posts.
	"Referrer-Policy": "same-origin",
	"Cache-Control": "no-store",
};

const html = (body: string, status = 200, extra: Record<string, string> = {}) =>
	new Response(body, { status, headers: { ...HEADERS, ...extra } });

const redirect = (to: string, extra: Record<string, string> = {}) =>
	new Response(null, { status: 303, headers: { ...HEADERS, Location: to, ...extra } });

/** A fix's country: its format's, or India for formats from before countries. */
const RULE_COUNTRY = "coalesce(json_extract(payload, '$.format.country'), 'IN')";
const RULE_BANK = "json_extract(payload, '$.bankName')";
/** Who sends a fix's SMS; formats from before roles count as banks only when they read an account. */
const RULE_ROLE =
	"coalesce(json_extract(payload, '$.format.senderRole'), CASE WHEN json_extract(payload, '$.format.output.accountLast4') IS NULL THEN 'other' ELSE 'bank' END)";
const HOLDS_MONEY = ["bank", "card", "wallet"];

/** A fix's sender role, as the app reads it. */
const senderRole = (format: Record<string, unknown>) =>
	typeof format.senderRole === "string"
		? format.senderRole
		: (format.output as Record<string, unknown> | undefined)?.accountLast4
			? "bank"
			: "other";

/** [params] as a query string, leaving out empty ones. */
function query(params: Record<string, string | null>) {
	const q = new URLSearchParams();
	for (const [k, v] of Object.entries(params)) if (v) q.set(k, v);
	const text = q.toString();
	return text ? `?${text}` : "";
}

/** A country or bank filter from the URL: a known value, or none. */
const picked = (url: URL, name: string, known: string[]) => {
	const v = url.searchParams.get(name);
	return v && known.includes(v) ? v : null;
};

/**
 * Country and bank pickers as a plain GET form (the pages run no scripts).
 * [keep] are the page's other query values, carried along.
 */
function filterForm(
	action: string,
	keep: Record<string, string | null>,
	countries: string[],
	banks: string[],
	country: string | null,
	bank: string | null,
	labels: Record<string, string> = {},
) {
	if (!countries.length && !banks.length) return "";
	const options = (values: string[], on: string | null, all: string) =>
		`<option value="">${all}</option>${values
			.map((v) => `<option value="${escape(v)}"${v === on ? " selected" : ""}>${escape(labels[v] ?? v)}</option>`)
			.join("")}`;
	const hidden = Object.entries(keep)
		.filter(([, v]) => v)
		.map(([k, v]) => `<input type="hidden" name="${k}" value="${escape(v!)}">`)
		.join("");
	return `<form method="get" action="${action}" class="filters">${hidden}
<select name="country" aria-label="Country">${options(countries, country, "All countries")}</select>
<select name="bank" aria-label="Bank or shop">${options(banks, bank, "All banks and shops")}</select>
<button type="submit">Filter</button>${country || bank ? ` <a href="${action}${query(keep)}">Clear</a>` : ""}</form>`;
}

const page = (title: string, body: string) => `<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>${escape(title)} · SimpleMoney community</title>
<style>
  :root { color-scheme: light dark; --accent: #2f6fde; --line: color-mix(in srgb, CanvasText 14%, transparent);
          --soft: color-mix(in srgb, CanvasText 6%, transparent); }
  body { font: 15px/1.5 system-ui, -apple-system, Segoe UI, Roboto, sans-serif; margin: 0; background: Canvas; color: CanvasText; }
  main { max-width: 980px; margin: 0 auto; padding: 20px; }
  h1 { font-size: 20px; margin: 0 0 16px; }
  h2 { font-size: 16px; margin: 24px 0 8px; }
  a { color: var(--accent); }
  nav { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; margin-bottom: 18px; }
  nav a { text-decoration: none; padding: 6px 12px; border-radius: 999px; background: var(--soft); color: inherit; }
  nav a.on { background: var(--accent); color: white; }
  nav form { margin-left: auto; }
  .count { opacity: .7; margin-left: 4px; }
  .card { border: 1px solid var(--line); border-radius: 14px; padding: 14px 16px; margin-bottom: 12px; }
  .head { display: flex; gap: 8px; align-items: baseline; flex-wrap: wrap; }
  .badge { font-size: 12px; padding: 2px 8px; border-radius: 999px; background: var(--soft); }
  .title { font-weight: 600; }
  .meta { font-size: 13px; opacity: .7; margin: 4px 0 8px; }
  .flag { color: #c77700; font-size: 14px; margin: 2px 0; }
  .preview { font: 13px/1.6 ui-monospace, Consolas, monospace; background: var(--soft); border-radius: 8px; padding: 8px 10px;
             white-space: pre-wrap; word-break: break-word; }
  .cap { color: var(--accent); font-weight: 600; }
  table.cols { border-collapse: collapse; font-size: 13px; }
  table.cols td { border: 1px solid var(--line); padding: 4px 8px; vertical-align: top; }
  table.cols tr:last-child td { color: var(--accent); font-weight: 600; }
  .actions { display: flex; gap: 8px; margin-top: 10px; flex-wrap: wrap; }
  button { font: inherit; padding: 7px 14px; border-radius: 10px; border: 0; cursor: pointer; background: var(--soft); color: inherit; }
  button.primary { background: var(--accent); color: white; font-weight: 600; }
  button.danger { color: #d33; }
  .note { padding: 10px 14px; border-radius: 10px; background: var(--soft); margin-bottom: 14px; }
  .error { color: #d33; }
  label.row { display: flex; justify-content: space-between; gap: 16px; align-items: center; padding: 10px 0; border-bottom: 1px solid var(--line); }
  input[type=number] { width: 90px; font: inherit; padding: 6px; border-radius: 8px; border: 1px solid var(--line); background: transparent; color: inherit; }
  input[type=password], input[type=text] { box-sizing: border-box; width: 100%; font: inherit; padding: 10px; border-radius: 10px;
         border: 1px solid var(--line); background: transparent; color: inherit; margin: 4px 0 12px; }
  details summary { cursor: pointer; font-size: 13px; opacity: .8; margin-top: 8px; }
  .log td { padding: 6px 10px 6px 0; font-size: 13px; vertical-align: top; border-bottom: 1px solid var(--line); }
  .muted { opacity: .7; }
  .card section { border-top: 1px solid var(--line); padding: 12px 0 2px; margin-top: 12px; }
  .card h3 { font-size: 12px; font-weight: 600; text-transform: uppercase; letter-spacing: .04em; opacity: .6; margin: 0 0 8px; }
  details summary.json { display: inline-block; list-style: none; margin-top: 14px; padding: 6px 12px; border-radius: 10px;
         background: var(--soft); opacity: 1; font-size: 13px; }
  details summary.json::-webkit-details-marker { display: none; }
  details[open] summary.json { margin-bottom: 8px; }
  .facts { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 10px 16px; }
  .fact { display: flex; flex-direction: column; gap: 2px; min-width: 0; }
  .fact .label { font-size: 12px; opacity: .7; }
  .fact .value { font-weight: 600; font-size: 14px; overflow-wrap: anywhere; }
  form.filters { display: flex; gap: 8px; flex-wrap: wrap; align-items: center; margin: 0 0 14px; }
  form.filters select { font: inherit; padding: 6px 10px; border-radius: 10px; border: 1px solid var(--line);
         background: Canvas; color: inherit; max-width: 100%; }
  .chip { display: inline-block; margin: 0 4px 4px 0; padding: 1px 8px; border-radius: 999px; background: var(--soft);
          color: var(--accent); font-size: 12px; font-weight: 600; }
</style></head>
<body><main>${body}</main></body></html>`;

function loginPage(error?: string) {
	return page(
		"Sign in",
		`<div style="max-width:360px;margin:12vh auto 0">
<h1>SimpleMoney community</h1>
<form method="post" action="/admin/login">
  <label>Username<input type="text" name="user" autocomplete="username" autocapitalize="none" spellcheck="false" required autofocus></label>
  <label>Password<input type="password" name="password" autocomplete="current-password" required></label>
  ${error ? `<p class="error" role="alert">${escape(error)}</p>` : ""}
  <button class="primary" type="submit">Sign in</button>
</form></div>`,
	);
}

async function nav(env: Env, on: string) {
	const { results } = await env.DB.prepare("SELECT status, count(*) AS n FROM rules GROUP BY status").all<{ status: Status; n: number }>();
	const counts = new Map(results.map((r) => [r.status, r.n]));
	const tab = (href: string, id: string, label: string, n?: number) =>
		`<a href="${href}"${on === id ? ' class="on"' : ""}>${label}${n === undefined ? "" : `<span class="count">${n}</span>`}</a>`;
	return `<nav>
${STATUSES.map((s) => tab(`/admin?view=${s}`, s, STATUS_LABEL[s], counts.get(s) ?? 0)).join("")}
${tab("/admin/sms-reports", "sms-reports", "SMS reports", (await env.DB.prepare("SELECT count(*) AS n FROM sms_reports").first<number>("n")) ?? 0)}
${tab("/admin/settings", "settings", "Settings")}
${tab("/admin/log", "log", "Log")}
<form method="post" action="/admin/logout"><button type="submit">Sign out</button></form>
</nav>`;
}

/** An SMS format as text: fixed words as they are, captured values as [amount] and so on. */
function smsPreview(format: Record<string, unknown>): string {
	const tokens = Array.isArray(format.tokens) ? (format.tokens as Record<string, unknown>[]) : [];
	const parts = tokens.map((t) => {
		if (t.op === "match_literal") return escape(String(t.value ?? ""));
		if (t.op === "match_end") return "";
		if (typeof t.op === "string" && t.op.startsWith("capture_")) {
			const name = String(t.name ?? t.op.slice(8));
			return name.startsWith("skip") ? `<span class="muted">…</span>` : `<span class="cap">[${escape(name)}]</span>`;
		}
		return `<span class="muted">{${escape(String(t.op))}}</span>`;
	});
	return `<div class="preview">${parts.join("")}</div>
<div class="meta"><span class="cap">[blue]</span> is read from each message; the rest must match exactly.</div>`;
}

const READ_LABEL: Record<string, string> = {
	amount: "Amount",
	accountLast4: "Account number",
	counterparty: "Payee",
	reference: "Reference",
	balance: "Balance",
	balanceMinor: "Balance",
	date: "Date",
};

/** What an SMS rule turns a message into, laid out like the app's transaction view. */
function resolvedPanel(payload: { bankName?: string; format: Record<string, unknown>; resolved?: { category?: string } }): string {
	const format = payload.format;
	// A shop's or biller's SMS: the sender is the payee, never an account.
	const shop = !HOLDS_MONEY.includes(senderRole(format));
	const outputs = (format.output && typeof format.output === "object" ? format.output : {}) as Record<string, Record<string, unknown>>;
	const output = Object.keys(outputs);
	// A field is read from the message when it comes from a capture; a fixed value is the
	// same on every message.
	const fixed = (k: string) => (typeof outputs[k]?.value === "string" ? (outputs[k].value as string) : null);
	const reads = output.filter((k) => fixed(k) === null).map((k) => READ_LABEL[k] ?? k);
	const source = (k: string, none: string) =>
		!output.includes(k) ? dim(none) : fixed(k) !== null ? `Always “${escape(fixed(k)!)}”` : "Read from the SMS";
	const type = format.direction === "credit" ? "Income (credit)" : format.direction === "debit" ? "Expense (debit)" : null;
	const hasAccount = output.includes("accountLast4");
	const category = payload.resolved?.category;
	const fact = (label: string, value: string) => `<div class="fact"><span class="label">${label}</span><span class="value">${value}</span></div>`;
	const dim = (text: string) => `<span class="muted">${text}</span>`;
	return `<div class="facts">
${fact("Type", type ?? dim("From the message"))}
${fact("Category", category ? escape(category) : dim("Not sent"))}
${fact("Account", shop ? dim("The bank’s SMS for it, or the user picks") : hasAccount ? source("accountLast4", "") : dim("User picks on review"))}
${fact("Payee", !output.includes("counterparty") && shop && payload.bankName ? `${escape(payload.bankName)} ${dim("(the sender)")}` : source("counterparty", "Not read"))}
${fact("Channel", typeof format.channel === "string" ? escape(format.channel) : dim("Not set"))}
${fact("Reads", reads.length ? reads.map((r) => `<span class="chip">${escape(r)}</span>`).join("") : dim("Nothing"))}
</div>`;
}

function statementPreview(signature: string, mapping: { columns: Record<string, number>; dateOrder: string; fallback: string }) {
	const cells = signature.split("|");
	const byColumn = new Map(Object.entries(mapping.columns).map(([field, column]) => [column, FIELD_LABEL[field] ?? field]));
	return `<div style="overflow-x:auto"><table class="cols"><tr>${cells.map((c) => `<td>${escape(c) || "<span class=muted>(blank)</span>"}</td>`).join("")}</tr>
<tr>${cells.map((_, i) => `<td>${byColumn.get(i) ?? ""}</td>`).join("")}</tr></table></div>
<div class="meta">Dates: ${escape(mapping.dateOrder)} · Rows with no direction: ${escape(mapping.fallback)}</div>`;
}

function actionsFor(rule: RuleRow, back: string) {
	const button = (action: Action, label: string, cls = "") =>
		`<button type="submit" name="action" value="${action}"${cls ? ` class="${cls}"` : ""}>${label}</button>`;
	const buttons = {
		waiting: button("approve", "Approve", "primary") + button("reject", "Reject", "danger"),
		live: button("hide", "Hide", "danger"),
		hidden: button("restore", "Restore", "primary") + button("reject", "Reject", "danger"),
		rejected: button("approve", "Approve anyway") + button("delete", "Delete", "danger"),
	}[rule.status];
	return `<form method="post" action="/admin/rule/${rule.hash}" class="actions">
<input type="hidden" name="back" value="${escape(back)}">${buttons}</form>`;
}

function ruleCard(rule: RuleRow, back: string, open = false) {
	const payload = JSON.parse(rule.payload);
	const flags: string[] = JSON.parse(rule.flags);
	const senders: string[] = JSON.parse(rule.senders);
	const sms = rule.kind === "sms_rule";
	const title = sms ? escape(payload.bankName) : `${rule.key.split("|").length} columns`;
	const country = sms ? String(payload.format?.country ?? "IN") : null;
	const role = sms ? senderRole(payload.format ?? {}) : null;
	const fact = (label: string, value: string) => `<div class="fact"><span class="label">${label}</span><span class="value">${value}</span></div>`;
	const section = (label: string, body: string) => `<section><h3>${label}</h3>${body}</section>`;
	// Who sent it, and what's been decided: first, so it's clear how far to trust it.
	const sentBy = `<div class="facts">
${sms ? fact("Sender IDs", senders.map((s) => `<span class="chip">${escape(s)}</span>`).join("")) : ""}
${fact("Phones", String(rule.installs))}
${fact("Networks", String(rule.networks))}
${fact("Reports", String(rule.reports))}
${fact("First sent", when(rule.first_seen))}
${fact("Last sent", when(rule.last_seen))}
${rule.app_version ? fact("App version", escape(rule.app_version)) : ""}
${rule.decided_at ? fact(STATUS_LABEL[rule.status], `${when(rule.decided_at)} by ${escape(rule.decided_by ?? "")}`) : ""}
</div>`;
	return `<div class="card">
<div class="head"><span class="badge">${KIND_LABEL[rule.kind]}</span>${country ? `<span class="badge">${escape(country)}</span>` : ""}${role && !HOLDS_MONEY.includes(role) ? `<span class="badge">${escape(role)}</span>` : ""}<span class="title">${title}</span></div>
${flags.map((f) => `<div class="flag">⚠ ${escape(f)}</div>`).join("")}
${section("Sent by", sentBy)}
${sms ? section("Message", smsPreview(payload.format)) + section("Reads as", resolvedPanel(payload)) : section("Columns", statementPreview(payload.signature, payload.mapping))}
<details${open ? " open" : ""}><summary class="json">View full JSON</summary>
<div class="preview">${escape(JSON.stringify(payload, null, 2))}</div>
<div class="meta">Hash <a href="/admin/rule/${rule.hash}">${rule.hash.slice(0, 12)}</a></div></details>
${actionsFor(rule, back)}
</div>`;
}

const NOTES: Record<string, string> = {
	approve: "Approved. Phones get it on their next update.",
	reject: "Rejected.",
	hide: "Hidden. Phones drop it on their next update.",
	restore: "Restored, with its reports cleared.",
	delete: "Deleted.",
	saved: "Settings saved.",
	signedout: "Every other session is signed out.",
};

function noteFrom(url: URL) {
	const done = url.searchParams.get("done");
	const published = Number(url.searchParams.get("published") ?? 0);
	const error = url.searchParams.get("error");
	if (error) return `<div class="note error">${escape(error)}</div>`;
	if (!done || !NOTES[done]) return "";
	return `<div class="note">${NOTES[done]}${published > 0 ? ` ${published} waiting fixes went live under the new rules.` : ""}</div>`;
}

async function listPage(env: Env, url: URL) {
	const view = (STATUSES as string[]).includes(url.searchParams.get("view") ?? "") ? (url.searchParams.get("view") as Status) : "waiting";
	const kind = url.searchParams.get("kind");
	const filter = kind === "sms_rule" || kind === "statement_layout" ? kind : null;
	// The countries and banks of this view's SMS fixes, for the pickers.
	const { results: seen } = await env.DB.prepare(
		`SELECT DISTINCT ${RULE_COUNTRY} AS country, ${RULE_BANK} AS bank, ${RULE_ROLE} AS role FROM rules WHERE status = ? AND kind = 'sms_rule'`,
	)
		.bind(view)
		.all<{ country: string; bank: string | null; role: string }>();
	// "Meesho · merchant": a shop is in the list, but isn't a bank.
	const labels = Object.fromEntries(
		seen.filter((r) => r.bank && !HOLDS_MONEY.includes(r.role)).map((r) => [r.bank!, `${r.bank} · ${r.role}`]),
	);
	const countries = [...new Set(seen.map((r) => r.country))].sort();
	const country = picked(url, "country", countries);
	const banks = [...new Set(seen.filter((r) => !country || r.country === country).map((r) => r.bank ?? ""))].filter(Boolean).sort();
	const bank = picked(url, "bank", banks);
	// Waiting: the most widely sent first. Others: the latest first.
	const order = view === "waiting" ? "networks DESC, last_seen DESC" : "coalesce(decided_at, last_seen) DESC";
	// A country or bank picked: SMS fixes only, as statements have neither.
	const { results } = await env.DB.prepare(
		`SELECT * FROM rules WHERE status = ?1 AND (?2 IS NULL OR kind = ?2)
		AND (?3 IS NULL OR (kind = 'sms_rule' AND ${RULE_COUNTRY} = ?3))
		AND (?4 IS NULL OR (kind = 'sms_rule' AND ${RULE_BANK} = ?4))
		ORDER BY ${order} LIMIT 100`,
	)
		.bind(view, filter, country, bank)
		.all<RuleRow>();
	const back = `/admin${query({ view, kind: filter, country, bank })}`;
	const kinds = [
		[null, "All"],
		["sms_rule", "SMS"],
		["statement_layout", "Statements"],
	]
		.map(([k, label]) => (k === filter ? `<b>${label}</b>` : `<a href="/admin${query({ view, kind: k, country, bank })}">${label}</a>`))
		.join(" · ");
	const filters = filter === "statement_layout" ? "" : filterForm("/admin", { view, kind: filter }, countries, banks, country, bank, labels);
	const empty = {
		waiting: "Nothing waiting. New fixes from phones show up here.",
		live: "No live fixes yet.",
		hidden: "Nothing hidden.",
		rejected: "Nothing rejected.",
	}[view];
	return page(
		STATUS_LABEL[view],
		`${await nav(env, view)}${noteFrom(url)}<p class="meta">${kinds}</p>${filters}
${results.length ? results.map((r) => ruleCard(r, back)).join("") : `<p class="muted">${country || bank ? "Nothing matches these filters." : empty}</p>`}`,
	);
}

async function rulePage(env: Env, url: URL, hash: string) {
	const rule = await env.DB.prepare("SELECT * FROM rules WHERE hash = ?").bind(hash).first<RuleRow>();
	if (!rule) return html(page("Not found", `${await nav(env, "")}<p>That fix is gone.</p>`), 404);
	const { results } = await env.DB.prepare("SELECT at, action, detail FROM audit WHERE hash = ? ORDER BY id DESC LIMIT 50")
		.bind(hash)
		.all<{ at: number; action: string; detail: string | null }>();
	return html(
		page(
			"Fix",
			`${await nav(env, rule.status)}${noteFrom(url)}${ruleCard(rule, `/admin/rule/${hash}`, true)}
<h2>History</h2><table class="log">${results.map((a) => `<tr><td>${when(a.at)}</td><td>${escape(a.action)}</td><td>${escape(a.detail ?? "")}</td></tr>`).join("")}</table>`,
		),
	);
}

async function settingsPage(env: Env, url: URL) {
	const settings = await loadSettings(env.DB);
	const rows = (Object.entries(SETTINGS) as [SettingName, (typeof SETTINGS)[SettingName]][])
		.map(([name, s]) =>
			s.max === 1
				? `<label class="row"><span>${escape(s.label)}</span><input type="checkbox" name="${name}" value="1"${settings[name] ? " checked" : ""}></label>`
				: `<label class="row"><span>${escape(s.label)}</span><input type="number" name="${name}" min="${s.min}" max="${s.max}" value="${settings[name]}" required></label>`,
		)
		.join("");
	return page(
		"Settings",
		`${await nav(env, "settings")}${noteFrom(url)}
<h1>Publishing rules</h1>
<p class="meta">A fix goes live by itself only when it has no warnings and enough different networks sent it. Phones on one network
(a home's Wi-Fi, say) count once. Fixes with warnings always wait for you. Saving runs these rules over everything waiting.</p>
<form method="post" action="/admin/settings">${rows}
<div class="actions"><button class="primary" type="submit">Save</button></div></form>
<h2>Sessions</h2>
<form method="post" action="/admin/logout-all" class="actions"><button type="submit" class="danger">Sign out everywhere else</button></form>`,
	);
}

async function logPage(env: Env) {
	const { results } = await env.DB.prepare("SELECT at, action, hash, detail FROM audit ORDER BY id DESC LIMIT 200").all<{
		at: number;
		action: string;
		hash: string | null;
		detail: string | null;
	}>();
	return page(
		"Log",
		`${await nav(env, "log")}<table class="log">${results
			.map(
				(a) =>
					`<tr><td>${when(a.at)}</td><td>${escape(a.action)}</td><td>${a.hash ? `<a href="/admin/rule/${a.hash}">${a.hash.slice(0, 12)}</a>` : ""}</td><td>${escape(a.detail ?? "")}</td></tr>`,
			)
			.join("")}</table>`,
	);
}

const REPORT_KIND: Record<string, string> = { missed: "Not read", detected: "Read, maybe wrong", other: "Other" };

/** Messages users reported from the app, newest first, as they sent them. */
async function smsReportsPage(env: Env, url: URL) {
	const kind = url.searchParams.get("kind");
	const filter = kind && kind in REPORT_KIND ? kind : null;
	const { results: seen } = await env.DB.prepare("SELECT DISTINCT country, bank, sender FROM sms_reports").all<{
		country: string | null;
		bank: string | null;
		sender: string;
	}>();
	const countries = [...new Set(seen.map((r) => r.country ?? ""))].filter(Boolean).sort();
	const country = picked(url, "country", countries);
	const banks = [...new Set(seen.filter((r) => !country || r.country === country).map((r) => r.bank ?? ""))].filter(Boolean).sort();
	const bank = picked(url, "bank", banks);
	const { results } = await env.DB.prepare(
		`SELECT * FROM sms_reports WHERE (?1 IS NULL OR kind = ?1) AND (?2 IS NULL OR country = ?2) AND (?3 IS NULL OR bank = ?3)
		ORDER BY at DESC, received_at DESC LIMIT 200`,
	)
		.bind(filter, country, bank)
		.all<SmsReportRow>();
	const by = url.searchParams.get("by") === "all" ? "all" : "user";
	const link = (k: string | null, b: string) => `/admin/sms-reports${query({ by: b, kind: k, country, bank })}`;
	const kinds = [[null, "All"], ...Object.entries(REPORT_KIND)]
		.map(([k, label]) => (k === filter ? `<b>${label}</b>` : `<a href="${link(k, by)}">${label}</a>`))
		.join(" · ");
	const views = [
		["user", "By user"],
		["all", "Newest first"],
	]
		.map(([b, label]) => (b === by ? `<b>${label}</b>` : `<a href="${link(filter, b)}">${label}</a>`))
		.join(" · ");
	const back = link(filter, by);
	const filters = filterForm("/admin/sms-reports", { by, kind: filter }, countries, banks, country, bank);
	// Every sender ID reported under the picked bank: what a rule must list.
	const senders = bank
		? [...new Set(seen.filter((r) => r.bank === bank && (!country || r.country === country)).map((r) => r.sender))].sort()
		: [];
	const matched = senders.length
		? `<p class="meta">Senders for ${escape(bank!)}: ${senders.map((s) => `<span class="chip">${escape(s)}</span>`).join("")}</p>`
		: "";
	const card = (r: SmsReportRow) => {
		const parsed = r.parsed ? `<details><summary>What the app read</summary><div class="preview">${escape(JSON.stringify(JSON.parse(r.parsed), null, 2))}</div></details>` : "";
		return `<div class="card">
<div class="head">${r.kind ? `<span class="badge">${escape(REPORT_KIND[r.kind] ?? r.kind)}</span>` : ""}${r.country ? `<span class="badge">${escape(r.country)}</span>` : ""}${r.fix ? `<a class="badge" href="/admin/rule/${r.fix}">Shared fix ${r.fix.slice(0, 8)}</a>` : ""}<span class="title">${r.bank ? `${escape(r.bank)} · ` : ""}${escape(r.sender)}</span></div>
<div class="meta">received ${when(r.received_at)} · reported ${when(r.at)}${by === "all" ? ` · user ${escape(r.phone)}` : ""}${r.app_version ? ` · app ${escape(r.app_version)}` : ""}${r.reason ? ` · ${escape(r.reason)}` : ""}</div>
<div class="preview">${escape(r.body)}</div>
${r.note ? `<div class="meta">Note: ${escape(r.note)}</div>` : ""}${r.contact ? `<div class="meta">Contact: ${escape(r.contact)}</div>` : ""}${parsed}
<form method="post" action="/admin/sms-reports/${r.id}" class="actions"><input type="hidden" name="back" value="${escape(back)}"><button type="submit" name="action" value="delete" class="danger">Delete</button></form>
</div>`;
	};
	let cards: string;
	if (by === "all") cards = results.map(card).join("");
	else {
		// One block per phone, the most recently active first (results are newest first).
		const users = new Map<string, SmsReportRow[]>();
		for (const r of results) users.set(r.phone, [...(users.get(r.phone) ?? []), r]);
		cards = [...users]
			.map(([phone, rows]) => {
				const contact = rows.find((r) => r.contact)?.contact;
				const versions = [...new Set(rows.map((r) => r.app_version).filter(Boolean))].join(", ");
				return `<details class="card"${users.size === 1 ? " open" : ""}>
<summary><b>User ${escape(phone)}</b> · ${rows.length} message${rows.length === 1 ? "" : "s"} · last ${when(rows[0].at)}${contact ? ` · ${escape(contact)}` : ""}${versions ? ` · app ${escape(versions)}` : ""}</summary>
<div style="margin-top:10px">${rows.map(card).join("")}</div>
<form method="post" action="/admin/sms-reports/user-${phone}" class="actions"><input type="hidden" name="back" value="${escape(back)}"><button type="submit" name="action" value="delete" class="danger">Delete this user’s reports</button></form>
</details>`;
			})
			.join("");
	}
	return page(
		"SMS reports",
		`${await nav(env, "sms-reports")}${noteFrom(url)}<p class="meta">${views}</p><p class="meta">${kinds}</p>${filters}${matched}
${cards || `<p class="muted">${country || bank ? "Nothing matches these filters." : "No reported messages yet."}</p>`}
${results.length ? `<form method="post" action="/admin/sms-reports/all" class="actions"><button type="submit" name="action" value="delete" class="danger">Delete all reports</button></form>` : ""}`,
	);
}

/** Only pages on this dashboard: a form can't send you anywhere else. */
const safeBack = (back: unknown) => {
	const s = typeof back === "string" ? back : "";
	return /^\/admin(\/rule\/[a-f0-9]{64}|\/sms-reports(\?[A-Za-z0-9_=&%+.~-]*)?|\?[A-Za-z0-9_=&%+.~-]*)?$/.test(s) ? s : "/admin";
};

const withNote = (to: string, note: string) => `${to}${to.includes("?") ? "&" : "?"}${note}`;

export async function dashboard(request: Request, env: Env, ip: string): Promise<Response> {
	const url = new URL(request.url);
	const path = url.pathname.replace(/\/+$/, "") || "/admin";
	if (!isSetUp(env)) return html(page("Not set up", "<p>The dashboard is off until its secrets are set. See README.md.</p>"), 503);

	if (request.method === "POST") {
		// A form posted from any other site is refused; SameSite=Strict also keeps the cookie off it.
		// Browsers that send "Origin: null" (privacy settings, extensions) still say where a post came from.
		const origin = request.headers.get("Origin");
		const sameSite = origin === url.origin || ((origin === null || origin === "null") && request.headers.get("Sec-Fetch-Site") === "same-origin");
		if (!sameSite) return html(page("Refused", "<p>Refused.</p>"), 403);
	}

	if (path === "/admin/login") {
		if (request.method !== "POST") return html(loginPage());
		if (!(await env.LOGIN_LIMIT.limit({ key: ip })).success) return html(loginPage("Too many tries. Wait a minute."), 429);
		const session = await signIn(env, await request.formData());
		if (!session) {
			await env.DB.prepare("INSERT INTO audit (at, action, detail) VALUES (?, 'sign-in failed', NULL)").bind(Date.now()).run();
			return html(loginPage("Wrong username or password."), 401);
		}
		return redirect("/admin", { "Set-Cookie": session });
	}

	if (!(await isSignedIn(request, env))) {
		return request.method === "GET" ? redirect("/admin/login") : html(loginPage("Sign in again."), 401);
	}

	if (path === "/admin/logout" && request.method === "POST") return redirect("/admin/login", { "Set-Cookie": signedOutCookie });
	if (path === "/admin/logout-all" && request.method === "POST") {
		await signOutEverywhere(env);
		return redirect("/admin/login", { "Set-Cookie": signedOutCookie });
	}

	const rule = path.match(/^\/admin\/rule\/([a-f0-9]{64})$/);
	if (rule && request.method === "POST") {
		const form = await request.formData();
		const action = String(form.get("action")) as Action;
		if (!["approve", "reject", "hide", "restore", "delete"].includes(action)) return html(page("Refused", "<p>Unknown action.</p>"), 400);
		const back = action === "delete" ? "/admin?view=rejected" : safeBack(form.get("back"));
		const error = await decide(env, rule[1], action);
		return redirect(withNote(back, error ? `error=${encodeURIComponent(error)}` : `done=${action}`));
	}
	if (rule) return rulePage(env, url, rule[1]);

	const reported = path.match(/^\/admin\/sms-reports\/([a-f0-9]{64}|all|user-[a-f0-9]{12})$/);
	if (reported && request.method === "POST") {
		const form = await request.formData();
		if (form.get("action") !== "delete") return html(page("Refused", "<p>Unknown action.</p>"), 400);
		const back = safeBack(form.get("back"));
		if (reported[1] === "all") await env.DB.prepare("DELETE FROM sms_reports").run();
		else if (reported[1].startsWith("user-")) await env.DB.prepare("DELETE FROM sms_reports WHERE phone = ?").bind(reported[1].slice(5)).run();
		else await env.DB.prepare("DELETE FROM sms_reports WHERE id = ?").bind(reported[1]).run();
		return redirect(withNote(back, "done=delete"));
	}
	if (path === "/admin/sms-reports") return html(await smsReportsPage(env, url));

	if (path === "/admin/settings" && request.method === "POST") {
		const changed = await saveSettings(env.DB, await request.formData());
		if (changed.length) await audit(env, "settings", null, changed.join(", "));
		const published = await publishWaiting(env);
		return redirect(`/admin/settings?done=saved&published=${published}`);
	}
	if (path === "/admin/settings") return html(await settingsPage(env, url));
	if (path === "/admin/log") return html(await logPage(env));
	if (path === "/admin" && request.method === "GET") return html(await listPage(env, url));
	return html(page("Not found", "<p>Not found.</p>"), 404);
}
