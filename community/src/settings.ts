/** What the dashboard's Settings page edits. Every value is a whole number; on/off is 1/0. */
export const SETTINGS = {
	accepting: { label: "Take new fixes from phones", min: 0, max: 1, initial: 1 },
	sms_auto: { label: "Publish SMS formats by themselves", min: 0, max: 1, initial: 1 },
	sms_min_networks: { label: "SMS: networks needed to publish", min: 1, max: 1000, initial: 3 },
	statement_auto: { label: "Publish statement layouts by themselves", min: 0, max: 1, initial: 1 },
	statement_min_networks: { label: "Statements: networks needed to publish", min: 1, max: 1000, initial: 2 },
	hide_min_reports: { label: "Hide a live fix after this many reports (0 = never)", min: 0, max: 1000, initial: 3 },
	hide_report_percent: { label: "…and when reports are at least this % of phones using it", min: 0, max: 100, initial: 30 },
} as const;

export type SettingName = keyof typeof SETTINGS;
export type Settings = Record<SettingName, number>;

/** Kept beside the settings but never shown: sign-in state. */
const INTERNAL = { session_epoch: 0 };
type InternalName = keyof typeof INTERNAL;

export async function loadSettings(db: D1Database): Promise<Settings> {
	const { results } = await db.prepare("SELECT name, value FROM settings").all<{ name: string; value: number }>();
	const saved = new Map(results.map((r) => [r.name, r.value]));
	return Object.fromEntries(
		Object.entries(SETTINGS).map(([name, s]) => [name, saved.get(name) ?? s.initial]),
	) as Settings;
}

/** Saves the values in [form] that are known and in range; returns what changed. */
export async function saveSettings(db: D1Database, form: FormData): Promise<string[]> {
	const current = await loadSettings(db);
	const changed: string[] = [];
	const writes: D1PreparedStatement[] = [];
	for (const [name, s] of Object.entries(SETTINGS) as [SettingName, (typeof SETTINGS)[SettingName]][]) {
		// An unticked checkbox sends nothing.
		const raw = s.max === 1 ? (form.get(name) === "1" ? "1" : "0") : form.get(name);
		const value = Number(raw);
		if (!Number.isInteger(value) || value < s.min || value > s.max || value === current[name]) continue;
		writes.push(setStatement(db, name, value));
		changed.push(`${name}: ${current[name]} → ${value}`);
	}
	if (writes.length) await db.batch(writes);
	return changed;
}

export async function internal(db: D1Database, name: InternalName): Promise<number> {
	const row = await db.prepare("SELECT value FROM settings WHERE name = ?").bind(name).first<number>("value");
	return row ?? INTERNAL[name];
}

export const setStatement = (db: D1Database, name: SettingName | InternalName, value: number) =>
	db.prepare("INSERT INTO settings (name, value) VALUES (?1, ?2) ON CONFLICT (name) DO UPDATE SET value = ?2").bind(name, value);
