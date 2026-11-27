// Makes the dashboard's secrets: a username and password, a session key and a
// hash salt. Writes them to .dev.vars (for `npm run dev`) and to
// ../secrets/community-secrets.json (for `npx wrangler secret bulk`).
// `--user NAME` picks the username (default: admin). Never overwrites: pass
// --force for a new password and session key (every session signs out); the
// hash salt is kept.
import { randomBytes, randomInt } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const devVars = resolve(here, "../.dev.vars");
const bulk = resolve(here, "../../secrets/community-secrets.json");
const userFlag = process.argv.indexOf("--user");
const user = userFlag > 0 ? process.argv[userFlag + 1] : "admin";

if (!user || user.length < 3) {
	console.error("The username needs at least 3 characters.");
	process.exit(1);
}
if (!process.argv.includes("--force") && existsSync(bulk)) {
	console.error(`Secrets exist already in ${bulk}. Pass --force to replace them.`);
	process.exit(1);
}

// The salt stays: a new one would count every phone that already sent a fix again.
const previous = existsSync(bulk) ? JSON.parse(readFileSync(bulk, "utf8")) : {};

// No look-alike characters, so it can be typed from a phone.
const readable = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const secrets = {
	ADMIN_USER: user,
	ADMIN_PASSWORD: Array.from({ length: 24 }, () => readable[randomInt(readable.length)]).join(""),
	SESSION_KEY: randomBytes(32).toString("hex"),
	HASH_SALT: previous.HASH_SALT ?? randomBytes(16).toString("hex"),
};

writeFileSync(devVars, Object.entries(secrets).map(([k, v]) => `${k}=${v}`).join("\n") + "\n");
mkdirSync(dirname(bulk), { recursive: true });
writeFileSync(bulk, JSON.stringify(secrets, null, 2) + "\n");

// The password isn't printed, so it stays out of terminal logs: open the file to read it.
console.log(`Username: ${user}
Password: in ${bulk} (ADMIN_PASSWORD)
Also saved to ${devVars} for local runs.

To use them on Cloudflare:  npx wrangler secret bulk ${bulk}`);
