package com.aash591.smsrestore;

import android.app.Activity;
import android.app.role.RoleManager;
import android.content.ContentValues;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.provider.Telephony;
import android.widget.TextView;

import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.util.HashSet;
import java.util.Set;

public final class MainActivity extends Activity {
    private static final int ROLE_REQUEST = 10;
    private static final String INPUT = "restore.jsonl";
    private static final String STATUS = "restore-status.json";
    private TextView message;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        message = new TextView(this);
        int pad = (int) (28 * getResources().getDisplayMetrics().density);
        message.setPadding(pad, pad * 2, pad, pad);
        message.setTextSize(18);
        setContentView(message);
        handle(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handle(intent);
    }

    private void handle(Intent intent) {
        RoleManager roles = getSystemService(RoleManager.class);
        if (!roles.isRoleHeld(RoleManager.ROLE_SMS)) {
            message.setText("Select Simple Money SMS Restore as the temporary SMS app.");
            startActivityForResult(roles.createRequestRoleIntent(RoleManager.ROLE_SMS), ROLE_REQUEST);
            return;
        }
        if (intent.getBooleanExtra("import", false)) startImport();
        else message.setText("Ready. Return to the restore script.");
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == ROLE_REQUEST) {
            message.setText(resultCode == RESULT_OK
                    ? "Ready. Return to the restore script."
                    : "SMS app selection was cancelled.");
        }
    }

    private void startImport() {
        message.setText("Restoring messages. Keep this app open...");
        new Thread(() -> {
            int inserted = 0;
            int skipped = 0;
            try {
                writeStatus("running", 0, 0, null);
                Set<String> existing = loadExisting();
                File input = new File(getFilesDir(), INPUT);
                try (BufferedReader reader = new BufferedReader(new InputStreamReader(
                        new FileInputStream(input), StandardCharsets.UTF_8))) {
                    String line;
                    while ((line = reader.readLine()) != null) {
                        if (line.isBlank()) continue;
                        JSONObject row = new JSONObject(line);
                        String address = row.getString("address");
                        String body = row.getString("body");
                        long date = row.getLong("dateMs");
                        int type = row.getInt("type");
                        String key = key(address, date, type, body);
                        if (existing.contains(key)) {
                            skipped++;
                            continue;
                        }

                        ContentValues values = new ContentValues();
                        values.put(Telephony.TextBasedSmsColumns.ADDRESS, address);
                        values.put(Telephony.TextBasedSmsColumns.BODY, body);
                        values.put(Telephony.TextBasedSmsColumns.DATE, date);
                        values.put(Telephony.TextBasedSmsColumns.TYPE, type);
                        if (row.has("dateSentMs") && !row.isNull("dateSentMs"))
                            values.put(Telephony.TextBasedSmsColumns.DATE_SENT, row.getLong("dateSentMs"));
                        if (row.has("read") && !row.isNull("read"))
                            values.put(Telephony.TextBasedSmsColumns.READ, row.getInt("read"));
                        if (row.has("seen") && !row.isNull("seen"))
                            values.put(Telephony.TextBasedSmsColumns.SEEN, row.getInt("seen"));
                        Uri result = getContentResolver().insert(Telephony.Sms.CONTENT_URI, values);
                        if (result == null) throw new IllegalStateException("SMS provider rejected an insert");
                        existing.add(key);
                        inserted++;
                    }
                } finally {
                    // The plaintext archive should not remain in app storage.
                    input.delete();
                }
                writeStatus("complete", inserted, skipped, null);
                int finalInserted = inserted;
                int finalSkipped = skipped;
                runOnUiThread(() -> message.setText(
                        "Restore complete: " + finalInserted + " added, " + finalSkipped + " already present."));
            } catch (Exception error) {
                writeStatus("failed", inserted, skipped,
                        error.getClass().getSimpleName() + ": " + error.getMessage());
                runOnUiThread(() -> message.setText("Restore failed. Return to the script for details."));
            }
        }, "sms-restore").start();
    }

    private Set<String> loadExisting() {
        Set<String> result = new HashSet<>();
        String[] columns = {"address", "date", "type", "body"};
        try (Cursor cursor = getContentResolver().query(
                Telephony.Sms.CONTENT_URI, columns, null, null, null)) {
            if (cursor == null) throw new IllegalStateException("SMS provider returned no cursor");
            while (cursor.moveToNext()) {
                result.add(key(cursor.getString(0), cursor.getLong(1),
                        cursor.getInt(2), cursor.getString(3)));
            }
        }
        return result;
    }

    private static String key(String address, long date, int type, String body) {
        return String.valueOf(address) + '\u0000' + date + '\u0000' + type + '\u0000' + String.valueOf(body);
    }

    private void writeStatus(String state, int inserted, int skipped, String error) {
        try {
            JSONObject status = new JSONObject();
            status.put("state", state);
            status.put("inserted", inserted);
            status.put("skipped", skipped);
            if (error != null) status.put("error", error);
            File temporary = new File(getFilesDir(), STATUS + ".tmp");
            try (BufferedWriter writer = new BufferedWriter(new OutputStreamWriter(
                    new FileOutputStream(temporary), StandardCharsets.UTF_8))) {
                writer.write(status.toString());
            }
            File target = new File(getFilesDir(), STATUS);
            if (!temporary.renameTo(target)) throw new IllegalStateException("Cannot publish status");
        } catch (Exception ignored) {
            // There is nowhere safer to report a status-file failure.
        }
    }
}
