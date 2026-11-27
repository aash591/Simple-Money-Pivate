# Simple Money ? Help Improve

Android app: **Submit** ? allow SMS access if requested ? encrypted full-inbox submission.
Exports all received SMS, including personal messages and codes. Sent SMS and MMS are excluded.
No password to type. The screen explains what is shared; tapping Submit starts the upload without an extra confirmation. No background collection.
The button shows **Please wait...** with a spinner during encryption/upload, then **Submit success** only after Telegram confirms delivery. Failed submissions can be retried.

## Standalone Telegram upload

The APK uploads encrypted archives directly to Telegram channel `-1004422446586` (@simpleuxi).
No relay server or ADB connection is required. Telegram uses HTTPS.
Build credentials are read from gitignored `.private/telegram.json` (`token`, `chat_id`).
The bot token is embedded in the APK for this private distribution and can be extracted by recipients.
The private decryption key is never embedded. The bot needs channel posting permission.

The button shows success only after Telegram returns an `ok` delivery receipt.
There is no automatic retry. If delivery cannot be confirmed, check the channel before retrying;
Telegram does not provide deduplication for this direct upload path. Archives are limited to 45 MiB.
The old `server/` implementation is optional legacy tooling and is not used by the app.
## Decrypt hundreds of submissions

Put downloaded ZIP attachments in `artifacts/recieved/`, then run:

```powershell
./smscollector/decrypt.ps1
# Or choose folders:
./smscollector/decrypt.ps1 -InputFolder D:/Downloads/inboxes -OutputFolder D:/SMS-data
```

Each new archive is saved sequentially as `artifacts/decrypted/1/inbox.jsonl`, then `2/inbox.jsonl`, etc.
Each numbered folder has `metadata.json` with the source filename and SHA-256 hashes.
Already completed archives are skipped by content hash, even if renamed. Failed archives do not stop the batch.
A process lock prevents concurrent batches from reusing numbers; incomplete files are staged before publishing.
Telegram filenames include manufacturer, model, date/time and a UUID. Download them into `artifacts/recieved/`.
Python 3.11+ is required for batch processing.
Java 17+ is required (Android Studio's bundled Java works).

**Back up `../artifacts/collector-private.der` once in a secure place.** It unlocks every submission made with this app's public key. Losing it makes those submissions unrecoverable. Do not distribute it with the APK. The key and exported data folders are ignored by Git. Anyone holding the key can decrypt the submissions.

The outer ZIP contains `inbox.zip` (AES-256 encrypted JSONL) and `password.rsa` (the random ZIP password encrypted with RSA-3072 OAEP SHA-256/MGF1 SHA-256). Ordinary unzip tools cannot unlock this envelope alone. The public key in the APK only encrypts; the private key stays on your computer. Encryption does not authenticate the sender.

## Build

```powershell
cd smscollector
./gradlew.bat :app:assembleDebug :collector-tools:installDist :collector-tools:selfTest
```

APK: `app/build/outputs/apk/debug/app-debug.apk` (testing build).

The public key is bundled at `app/src/main/assets/collector-public.der`. Only for a new collector setup with neither key present:

```powershell
./gradlew.bat :collector-tools:run --args="keygen ../artifacts/collector-private.der app/src/main/assets/collector-public.der"
```

Key generation refuses to overwrite existing keys. Retain the same pair across app updates.
Encrypted exports are deleted after a confirmed upload; failed exports remain for retry. Android Clear storage removes them. Decrypted desktop files contain sensitive SMS data.
