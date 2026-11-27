// End-to-end check of a running community worker on a fresh local database:
// `npm run migrate:local`, `npm run dev`, then `npm test [base-url]`.
// Reads the dashboard secrets from .dev.vars to sign in.
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const BASE = process.argv[2] ?? "http://localhost:8787";
const vars = Object.fromEntries(
	readFileSync(resolve(dirname(fileURLToPath(import.meta.url)), "../.dev.vars"), "utf8")
		.split("\n")
		.filter((l) => l.includes("="))
		.map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1).trim()]),
);

const step = (name) => console.log(`✓ ${name}`);
const install = () => randomBytes(16).toString("hex");

// Each call looks like a different network, as phones on different homes' Wi-Fi would.
let ipCounter = 0;
const post = (path, body, ip = `10.0.${++ipCounter}.1`) =>
	fetch(`${BASE}${path}`, {
		method: "POST",
		headers: { "Content-Type": "application/json", "CF-Connecting-IP": ip },
		body: JSON.stringify(body),
	});

const smsRule = (extra = {}) => ({
	kind: "sms_rule",
	payload: {
		bankName: "Test Bank",
		senders: ["TSTBNK"],
		format: {
			direction: "debit",
			channel: "upi",
			tokens: [
				{ op: "match_literal", value: "Rs." },
				{ op: "capture_money", name: "amount", maxLength: 32 },
				{ op: "match_literal", value: " debited from A/c " },
				{ op: "capture_account", name: "account", maxLength: 32 },
				{ op: "match_end" },
			],
			output: { amount: { capture: "amount" } },
			...extra,
		},
	},
});

const layout = (dateOrder = "dayFirst") => ({
	kind: "statement_layout",
	payload: {
		signature: "txn date|narration|withdrawal|deposit|balance",
		mapping: { columns: { date: 0, description: 1, debit: 2, credit: 3, balance: 4 }, dateOrder, fallback: "debit" },
	},
});

// --- the phone side ---

let res = await fetch(`${BASE}/v1/pack`);
assert.equal(res.status, 200);
const firstTag = res.headers.get("ETag");
assert.deepEqual((await res.json()).sms, []);
res = await fetch(`${BASE}/v1/pack`, { headers: { "If-None-Match": firstTag } });
assert.equal(res.status, 304);
step("empty pack, then 304 for an unchanged one");

res = await post("/v1/submit", { install: "nope", items: [smsRule()] });
assert.equal(res.status, 400);
res = await post("/v1/submit", { install: install(), items: [{ kind: "sms_rule", payload: { bankName: "X", senders: ["bad sender!"], format: {} } }] });
assert.equal((await res.json()).results[0].error, "senders");
step("bad installs and bad fixes are refused");

// SMS formats publish at 3 networks by default.
const phones = [install(), install(), install()];
res = await post("/v1/submit", { install: phones[0], appVersion: "1.0.0", items: [smsRule()] });
const { hash: smsHash, status } = (await res.json()).results[0];
assert.equal(status, "waiting");
await post("/v1/submit", { install: phones[0], items: [smsRule()] });
res = await post("/v1/submit", { install: phones[1], items: [smsRule({ id: "user.test_bank.r9", senders: ["X"] })] });
assert.equal((await res.json()).results[0].status, "waiting", "the same phone twice counts once; id and senders don't change the fix");
// Two phones on one network count as one.
await post("/v1/submit", { install: install(), items: [smsRule()] }, "10.9.9.1");
res = await post("/v1/submit", { install: install(), items: [smsRule()] }, "10.9.9.2");
assert.equal((await res.json()).results[0].status, "live", "3 networks publish it");
res = await fetch(`${BASE}/v1/pack`, { headers: { "If-None-Match": firstTag } });
assert.equal(res.status, 200);
const pack = await res.json();
assert.equal(pack.sms.length, 1);
assert.equal(pack.sms[0].hash, smsHash);
assert.deepEqual(pack.sms[0].senders, ["TSTBNK"]);
assert.equal(pack.sms[0].format.id, undefined);
step("an SMS format goes live at 3 networks and lands in the pack");

// A number in the fixed text could be someone's balance: it waits for you however many send it.
const personal = smsRule();
personal.payload.format.tokens[2] = { op: "match_literal", value: " debited from A/c 123456 " };
let personalHash;
for (let i = 0; i < 4; i++) {
	res = await post("/v1/submit", { install: install(), items: [personal] });
	({ hash: personalHash } = (await res.json()).results[0]);
}
res = await post("/v1/submit", { install: install(), items: [personal] });
assert.equal((await res.json()).results[0].status, "waiting");
step("a format with a number in its fixed text waits for review");

// --- the dashboard ---

res = await fetch(`${BASE}/admin`, { redirect: "manual" });
assert.equal(res.status, 303);
assert.equal(res.headers.get("Location"), "/admin/login");
step("the dashboard needs signing in");

const login = (user, password, origin = BASE) =>
	fetch(`${BASE}/admin/login`, {
		method: "POST",
		redirect: "manual",
		headers: { "Content-Type": "application/x-www-form-urlencoded", Origin: origin },
		body: new URLSearchParams({ user, password }),
	});

res = await login(vars.ADMIN_USER, "wrong-password-123");
assert.equal(res.status, 401);
res = await login("someone", vars.ADMIN_PASSWORD);
assert.equal(res.status, 401);
res = await login(vars.ADMIN_USER, vars.ADMIN_PASSWORD, "https://evil.example");
assert.equal(res.status, 403);
res = await fetch(`${BASE}/admin/login`, {
	method: "POST",
	redirect: "manual",
	headers: { "Content-Type": "application/x-www-form-urlencoded", Origin: "null", "Sec-Fetch-Site": "cross-site", "CF-Connecting-IP": "10.8.0.1" },
	body: new URLSearchParams({ user: vars.ADMIN_USER, password: vars.ADMIN_PASSWORD }),
});
assert.equal(res.status, 403);
step("wrong password, wrong username and other sites are refused");

// What Chrome sends from this site's own form under some referrer settings.
res = await fetch(`${BASE}/admin/login`, {
	method: "POST",
	redirect: "manual",
	headers: { "Content-Type": "application/x-www-form-urlencoded", Origin: "null", "Sec-Fetch-Site": "same-origin", "CF-Connecting-IP": "10.8.0.2" },
	body: new URLSearchParams({ user: vars.ADMIN_USER, password: vars.ADMIN_PASSWORD }),
});
assert.equal(res.status, 303);
step("a browser's own post with Origin: null still signs in");

res = await login(vars.ADMIN_USER, vars.ADMIN_PASSWORD);
assert.equal(res.status, 303, await res.text());
const cookie = res.headers.get("Set-Cookie").split(";")[0];
assert.match(res.headers.get("Set-Cookie"), /HttpOnly; SameSite=Strict/);
step("signs in with username + password");

const admin = (path, form) =>
	fetch(`${BASE}${path}`, {
		method: form ? "POST" : "GET",
		redirect: "manual",
		headers: { Cookie: cookie, Origin: BASE, ...(form ? { "Content-Type": "application/x-www-form-urlencoded" } : {}) },
		body: form ? new URLSearchParams(form) : undefined,
	});

res = await admin("/admin?view=waiting");
let page = await res.text();
assert.equal(res.status, 200);
assert.match(res.headers.get("Content-Security-Policy"), /default-src 'none'/);
assert.ok(page.includes(personalHash.slice(0, 12)));
assert.ok(page.includes("has a number"));
step("waiting list shows the held format and why");

res = await fetch(`${BASE}/admin/rule/${personalHash}`, {
	method: "POST",
	redirect: "manual",
	headers: { Cookie: cookie, "Content-Type": "application/x-www-form-urlencoded" },
	body: new URLSearchParams({ action: "approve" }),
});
assert.equal(res.status, 403);
step("a dashboard post without this site's Origin is refused");

res = await admin(`/admin/rule/${personalHash}`, { action: "reject", back: "/admin?view=waiting" });
assert.equal(res.status, 303);
assert.equal(res.headers.get("Location"), "/admin?view=waiting&done=reject");
res = await admin(`/admin/rule/${personalHash}`, { action: "delete" });
assert.equal(res.status, 303);
res = await admin(`/admin/rule/${personalHash}`);
assert.equal(res.status, 404);
step("reject, then delete");

// Statements: 2 networks by default; you lower it to 1 and saving publishes what qualifies.
res = await post("/v1/submit", { install: install(), items: [layout()] });
const layoutHash = (await res.json()).results[0].hash;
res = await admin("/admin/settings", {
	accepting: "1",
	sms_auto: "1",
	sms_min_networks: "3",
	statement_auto: "1",
	statement_min_networks: "1",
	hide_min_reports: "2",
	hide_report_percent: "30",
});
assert.equal(res.headers.get("Location"), "/admin/settings?done=saved&published=1");
step("saving settings publishes waiting fixes that now qualify");

// A second mapping for the same columns can't go live by itself.
res = await post("/v1/submit", { install: install(), items: [layout("monthFirst")] });
const otherHash = (await res.json()).results[0].hash;
res = await admin(`/admin/rule/${otherHash}`);
assert.ok((await res.text()).includes("Another live layout has the same columns"));
// Approving it by hand replaces the first.
await admin(`/admin/rule/${otherHash}`, { action: "approve" });
let current = await (await fetch(`${BASE}/v1/pack`)).json();
assert.deepEqual(current.statements.map((s) => s.hash), [otherHash]);
assert.equal(current.statements[0].mapping.dateOrder, "monthFirst");
step("a clashing layout waits; approving it replaces the old one");

// Reports hide a live fix: 2 reports, and at least 30% of its 4 phones.
await post("/v1/report", { install: phones[0], hash: smsHash });
current = await (await fetch(`${BASE}/v1/pack`)).json();
assert.equal(current.sms.length, 1);
await post("/v1/report", { install: phones[1], hash: smsHash });
current = await (await fetch(`${BASE}/v1/pack`)).json();
assert.equal(current.sms.length, 0);
step("reports hide a live fix");

await admin(`/admin/rule/${smsHash}`, { action: "restore" });
current = await (await fetch(`${BASE}/v1/pack`)).json();
assert.equal(current.sms.length, 1);
step("restore puts it back");

// Reports name their bank and country, and the dashboard filters by both.
res = await post("/v1/sms-reports", {
	install: install(),
	messages: [
		{ address: "AD-ADCBNK", body: "Your card was used for AED 12.50 at ENOC.", dateMs: 1, kind: "missed", bank: "ADCB", country: "AE" },
		{ address: "AD-ADCBAL", body: "AED 40.00 debited from a/c XX1234.", dateMs: 2, kind: "missed", bank: "ADCB", country: "AE" },
		{ address: "VM-HDFCBK", body: "Rs.500.00 debited from A/c XX4321.", dateMs: 3, kind: "missed", bank: "HDFC Bank", country: "IN" },
		{ address: "VM-OTHER", body: "Rs.9.00 paid.", dateMs: 4, kind: "missed", country: "in" },
	],
});
assert.equal(res.status, 200);
res = await admin("/admin/sms-reports?by=all&country=AE");
let text = await res.text();
assert.ok(text.includes("ADCB · AD-ADCBNK") && text.includes("AED 40.00"));
assert.ok(!text.includes("HDFCBK"));
res = await admin("/admin/sms-reports?by=all&country=AE&bank=ADCB");
text = await res.text();
assert.ok(text.includes("Senders for ADCB:") && text.includes("AD-ADCBAL"));
res = await admin("/admin/sms-reports?by=all&bank=HDFC%20Bank");
text = await res.text();
assert.ok(text.includes("Rs.500.00") && !text.includes("AED 12.50"));
// An unknown value is no filter; a lowercase country is not stored.
res = await admin("/admin/sms-reports?by=all&country=ZZ");
text = await res.text();
assert.ok(text.includes("AED 12.50") && text.includes("Rs.9.00"));
assert.ok(!text.includes('<option value="in"'));
step("SMS reports filter by country and bank, and list a bank's senders");

res = await admin("/admin?view=live&kind=sms_rule&country=IN&bank=Test%20Bank");
text = await res.text();
assert.ok(text.includes("Test Bank") && text.includes('<option value="IN" selected>'));
res = await admin("/admin?view=live&country=IN&bank=Nobody");
assert.ok((await res.text()).includes("Test Bank"));
step("fixes filter by country and bank");

// A format that reads no account number is a shop's or biller's: its sender is
// the payee, and the bank picker says it isn't a bank.
res = await admin("/admin?view=live&kind=sms_rule");
text = await res.text();
assert.ok(text.includes("Test Bank <span class=\"muted\">(the sender)</span>"));
assert.ok(text.includes(">Test Bank · other</option>"));
assert.ok(text.includes("All banks and shops"));
step("a shop's sender shows as the payee, not a bank");

// A report from Shared fixes names the fix that read it; a bad ID is dropped.
await post("/v1/sms-reports", {
	install: install(),
	messages: [
		{ address: "JK-MESHO-S", body: "Refund for Kurti of Rs.499 is successfully processed.", dateMs: 5, kind: "detected", bank: "Meesho", country: "IN", fix: smsHash },
		{ address: "JK-MESHO-S", body: "Refund for Saree of Rs.99 is successfully processed.", dateMs: 6, kind: "detected", bank: "Meesho", country: "IN", fix: "nope" },
	],
});
res = await admin("/admin/sms-reports?by=all&bank=Meesho");
text = await res.text();
assert.ok(text.includes(`href="/admin/rule/${smsHash}">Shared fix ${smsHash.slice(0, 8)}</a>`));
assert.equal(text.split("Shared fix ").length - 1, 1);
step("a report from Shared fixes links to the fix");

const filtered = "/admin/sms-reports?by=all&country=AE&bank=ADCB";
res = await admin("/admin/sms-reports/all", { action: "delete", back: filtered });
assert.ok(res.headers.get("Location").startsWith(filtered));
step("a filtered page is where a dashboard action returns");

res = await admin("/admin/log");
assert.ok((await res.text()).includes("settings"));
await admin("/admin/logout-all", {});
res = await admin("/admin");
assert.equal(res.status, 303);
step("sign out everywhere ends the session");

console.log("All good.");
