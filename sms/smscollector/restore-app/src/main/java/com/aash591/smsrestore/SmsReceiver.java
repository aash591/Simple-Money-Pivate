package com.aash591.smsrestore;

import android.content.BroadcastReceiver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.provider.Telephony;
import android.telephony.SmsMessage;

public final class SmsReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        // A default SMS app is responsible for recording SMS_DELIVER broadcasts.
        // Keep a message that happens to arrive during the short restore window.
        SmsMessage[] parts = Telephony.Sms.Intents.getMessagesFromIntent(intent);
        if (parts == null || parts.length == 0) return;
        StringBuilder body = new StringBuilder();
        for (SmsMessage part : parts) body.append(part.getMessageBody());
        ContentValues values = new ContentValues();
        values.put(Telephony.TextBasedSmsColumns.ADDRESS, parts[0].getOriginatingAddress());
        values.put(Telephony.TextBasedSmsColumns.BODY, body.toString());
        values.put(Telephony.TextBasedSmsColumns.DATE, parts[0].getTimestampMillis());
        values.put(Telephony.TextBasedSmsColumns.TYPE, Telephony.Sms.MESSAGE_TYPE_INBOX);
        values.put(Telephony.TextBasedSmsColumns.READ, 0);
        values.put(Telephony.TextBasedSmsColumns.SEEN, 0);
        context.getContentResolver().insert(Telephony.Sms.Inbox.CONTENT_URI, values);
    }
}
