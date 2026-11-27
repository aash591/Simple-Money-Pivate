# Restore decrypted SMS to Android

`restore_messages.py` restores one message set from `artifacts/decrypted/` to
one connected Android emulator or physical device. It accepts both collector
`inbox.jsonl` files and full-device `all_sms.jsonl` snapshots.

Enable **Developer options** and **USB debugging**, connect and authorize the
device, then run from the repository root:

```powershell
# Validate only; the device is not changed.
python sms/restore_messages.py vivo_V2510 --dry-run

# Restore by artifact-folder name.
sms/restore.bat vivo_V2510

# Choose a device when more than one is connected.
sms/restore.bat vivo_V2510 --serial emulator-5554
```

The script shows the exact device and message count and requires typing
`RESTORE`. Pass `--yes` for unattended use. A folder path or direct JSONL path
can be used instead of a folder name.

Android permits only the default SMS app to write the system SMS database. The
script therefore builds and installs a small debug helper, temporarily assigns
the SMS role (or opens Android's role confirmation screen), imports the data,
restores the former default SMS app, and uninstalls the helper. If the former
app cannot be restored automatically, Android's Default apps screen is opened
and the helper is left installed so it can be changed safely.

Messages are deduplicated by sender, timestamp, type, and body, so retrying a
partly completed restore does not create duplicates. Original SMS database IDs
are intentionally not reused. Address, body, received/sent times, inbox/sent
type, and read/seen flags are preserved when present. Collector exports without
a type are restored as received inbox messages.

The plaintext is copied through short-lived local and device staging files into
the helper's private storage; both staging copies are deleted immediately and
the private copy is deleted after import. Message bodies are never printed. `metadata.json` SHA-256 is checked
when present. The helper also records any SMS that arrives while it temporarily
holds the SMS role.

Requirements: Android 10+, Python 3.11+, Android SDK platform tools, and Java 17+. The script
finds `adb` and Android Studio's bundled Java in their common Windows locations.
