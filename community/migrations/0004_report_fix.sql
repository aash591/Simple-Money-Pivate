-- The shared fix a report came from, when the user reported it from Shared
-- fixes: the message it read, linked to the fix it read it with.
ALTER TABLE sms_reports ADD COLUMN fix TEXT;
