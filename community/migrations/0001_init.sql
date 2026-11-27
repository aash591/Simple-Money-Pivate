-- One shared fix: an SMS format or a statement layout, keyed by the hash of
-- its canonical JSON so the same fix from many phones is one row.
CREATE TABLE rules (
	hash TEXT PRIMARY KEY,
	kind TEXT NOT NULL CHECK (kind IN ('sms_rule', 'statement_layout')),
	-- SMS: the bank's slug. Statement: the header signature.
	key TEXT NOT NULL,
	-- Canonical JSON: { bankName, format } or { signature, mapping }.
	payload TEXT NOT NULL,
	-- SMS only: every sender ID phones sent with this format (JSON array).
	senders TEXT NOT NULL DEFAULT '[]',
	-- waiting | live | rejected | hidden
	status TEXT NOT NULL DEFAULT 'waiting',
	-- Why it needs a person to look at it (JSON array of short notes).
	flags TEXT NOT NULL DEFAULT '[]',
	installs INTEGER NOT NULL DEFAULT 0,
	networks INTEGER NOT NULL DEFAULT 0,
	reports INTEGER NOT NULL DEFAULT 0,
	app_version TEXT,
	first_seen INTEGER NOT NULL,
	last_seen INTEGER NOT NULL,
	decided_at INTEGER,
	-- 'you' or 'auto'
	decided_by TEXT
);
CREATE INDEX rules_status ON rules (status, kind, last_seen);
CREATE INDEX rules_key ON rules (kind, key);

-- Who sent or reported a fix: salted hashes only, one row per phone.
CREATE TABLE votes (
	hash TEXT NOT NULL,
	install TEXT NOT NULL,
	network TEXT NOT NULL,
	type TEXT NOT NULL CHECK (type IN ('submit', 'report')),
	at INTEGER NOT NULL,
	PRIMARY KEY (hash, type, install)
);

CREATE TABLE settings (name TEXT PRIMARY KEY, value INTEGER NOT NULL);

-- The file every phone downloads: all live fixes.
CREATE TABLE pack (
	id INTEGER PRIMARY KEY CHECK (id = 1),
	version INTEGER NOT NULL,
	etag TEXT NOT NULL,
	body TEXT NOT NULL,
	built_at INTEGER NOT NULL
);

CREATE TABLE audit (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	at INTEGER NOT NULL,
	action TEXT NOT NULL,
	hash TEXT,
	detail TEXT
);
CREATE INDEX audit_at ON audit (at);
