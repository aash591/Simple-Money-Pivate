-- Messages users chose to report in Help › Report SMS, kept readable for the
-- dashboard. Banks already mask account numbers, and the app never offers
-- personal or one-time-password messages. One row per message, keyed by a hash
-- of sender, time and text so a resend is not stored twice.
CREATE TABLE sms_reports (
	id TEXT PRIMARY KEY,
	at INTEGER NOT NULL,
	-- A salted hash of the phone's install ID, shortened: groups one phone's reports.
	phone TEXT NOT NULL,
	app_version TEXT,
	sender TEXT NOT NULL,
	body TEXT NOT NULL,
	received_at INTEGER,
	-- missed | detected | other
	kind TEXT,
	reason TEXT,
	-- What the parser read (JSON), for "detected".
	parsed TEXT,
	note TEXT,
	-- Given by the user, only if they want a reply.
	contact TEXT
);
CREATE INDEX sms_reports_at ON sms_reports (at);
