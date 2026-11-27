/** The Workers rate limiting binding. */
export interface RateLimit {
	limit(options: { key: string }): Promise<{ success: boolean }>;
}

export interface Env {
	DB: D1Database;
	SUBMIT_LIMIT: RateLimit;
	LOGIN_LIMIT: RateLimit;
	FEEDBACK_LIMIT: RateLimit;
	/** Dashboard sign-in. */
	ADMIN_USER: string;
	ADMIN_PASSWORD: string;
	/** Signs dashboard session cookies. Changing it signs every session out. */
	SESSION_KEY: string;
	/** Salts the install and network hashes, so they can't be matched to anything outside this database. */
	HASH_SALT: string;
	/** The bot that posts issue reports, and the channel it posts to (feedback.ts). Unset: reports are refused with 503. */
	TELEGRAM_BOT_TOKEN?: string;
	TELEGRAM_CHAT_ID?: string;
}
