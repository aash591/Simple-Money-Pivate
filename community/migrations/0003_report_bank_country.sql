-- The bank a reported message is from (as the app knew it, or as the user
-- typed it) and its country, so reports can be filtered and a sender matched
-- to its bank. Older reports have neither.
ALTER TABLE sms_reports ADD COLUMN bank TEXT;
ALTER TABLE sms_reports ADD COLUMN country TEXT;
CREATE INDEX sms_reports_bank ON sms_reports (country, bank);
