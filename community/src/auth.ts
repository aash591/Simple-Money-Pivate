import { hmac, sameSecret } from "./crypto";
import type { Env } from "./env";
import { internal, setStatement } from "./settings";

const COOKIE = "__Host-sm_admin";
const SESSION_HOURS = 8;

/** Whether the secrets are there and strong enough; the dashboard stays shut until they are. */
export const isSetUp = (env: Env) =>
	(env.ADMIN_USER?.length ?? 0) >= 3 && (env.ADMIN_PASSWORD?.length ?? 0) >= 8 && (env.SESSION_KEY?.length ?? 0) >= 32 && (env.HASH_SALT?.length ?? 0) >= 16;

const cookie = (value: string, maxAge: number) => `${COOKIE}=${value}; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=${maxAge}`;

export const signedOutCookie = cookie("", 0);

/** Checks the username and password; returns a Set-Cookie value, or null. */
export async function signIn(env: Env, form: FormData): Promise<string | null> {
	// Both are always checked, so the time taken doesn't say which one was wrong.
	const [userOk, passwordOk] = await Promise.all([
		sameSecret(String(form.get("user") ?? "").trim(), env.ADMIN_USER),
		sameSecret(String(form.get("password") ?? ""), env.ADMIN_PASSWORD),
	]);
	if (!userOk || !passwordOk) return null;
	const expires = Date.now() + SESSION_HOURS * 3_600_000;
	const epoch = await internal(env.DB, "session_epoch");
	return cookie(`${expires}.${await hmac(env.SESSION_KEY, `${expires}.${epoch}`)}`, SESSION_HOURS * 3600);
}

export async function isSignedIn(request: Request, env: Env): Promise<boolean> {
	const m = (request.headers.get("Cookie") ?? "").match(/(?:^|;\s*)__Host-sm_admin=(\d+)\.([a-f0-9]{64})/);
	if (!m || Number(m[1]) < Date.now()) return false;
	const epoch = await internal(env.DB, "session_epoch");
	return sameSecret(m[2], await hmac(env.SESSION_KEY, `${m[1]}.${epoch}`));
}

/** Ends every session, on every browser. */
export async function signOutEverywhere(env: Env) {
	await setStatement(env.DB, "session_epoch", (await internal(env.DB, "session_epoch")) + 1).run();
}
