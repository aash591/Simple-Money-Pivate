package com.aash591.SimpleMoney

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.ClipData
import androidx.core.content.FileProvider
import java.io.File
import java.util.UUID
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import android.provider.ContactsContract.CommonDataKinds.Phone
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Picks a person for a debt through the system contact picker, which hands
 * over just the one contact chosen — so the app never needs the contacts
 * permission — and shares debt reminders through the system share sheet.
 */
class PeopleBridge(private val activity: FlutterFragmentActivity) {
    private var pending: MethodChannel.Result? = null

    private val picker = activity.registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) { outcome ->
        val result = pending ?: return@registerForActivityResult
        pending = null
        val uri = outcome.data?.data
        if (outcome.resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return@registerForActivityResult
        }
        try {
            activity.contentResolver.query(
                uri, arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER), null, null, null
            ).use { cursor ->
                if (cursor == null || !cursor.moveToFirst()) {
                    result.success(null)
                } else {
                    result.success(mapOf("name" to cursor.getString(0), "phone" to cursor.getString(1)))
                }
            }
        } catch (error: Exception) {
            result.error("unreadable", "Could not read that contact.", null)
        }
    }

    /** Share a private cached file using its real MIME type and read-only URI. */
    private fun shareDebtStatement(bytes: ByteArray?, mime: String?, result: MethodChannel.Result, report: Boolean = false) {
        val extension = when (mime) {
            "image/png" -> "png"
            "application/pdf" -> "pdf"
            else -> null
        }
        val header = when (extension) {
            "png" -> listOf(137,80,78,71,13,10,26,10).map { it.toByte() }
            "pdf" -> "%PDF-".encodeToByteArray().toList()
            else -> emptyList()
        }
        if (extension == null || bytes == null || bytes.size < header.size ||
            bytes.size > 100_000_000 || bytes.take(header.size) != header) {
            result.error("invalid", "Could not prepare the document.", null)
            return
        }
        Thread {
            var file: File? = null
            try {
                val dir = File(activity.cacheDir, "debt_statements")
                check(dir.isDirectory || dir.mkdirs()) { "Could not prepare the statement." }
                val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
                dir.listFiles()?.filter {
                    it.isFile && (it.name.startsWith("SimpleMoney-Debt-") || it.name.startsWith("SimpleMoney-Report-")) &&
                        it.extension in setOf("png", "pdf") && it.lastModified() < cutoff
                }?.forEach { it.delete() }
                val stamp = SimpleDateFormat("yyyy-MM-dd-HHmmss", Locale.US).format(Date())
                val prefix = if (report) "SimpleMoney-Report" else "SimpleMoney-Debt"
                val created = File(dir, "$prefix-${stamp}-${UUID.randomUUID().toString().take(4)}.$extension")
                file = created
                created.writeBytes(bytes)
                val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.debt_statements", created)
                activity.runOnUiThread {
                    try {
                        if (activity.isFinishing || activity.isDestroyed) {
                            created.delete()
                            result.error("closed", "Sharing was cancelled.", null)
                            return@runOnUiThread
                        }
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            clipData = ClipData.newUri(activity.contentResolver, if (report) "Financial report" else "Debt statement", uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        activity.startActivity(Intent.createChooser(send, if (report) "Share financial report" else "Share debt statement"))
                        result.success(null)
                    } catch (error: Exception) {
                        created.delete()
                        result.error("share_failed", "Could not open sharing.", null)
                    }
                }
            } catch (error: Exception) {
                file?.delete()
                activity.runOnUiThread { result.error("share_failed", "Could not prepare the statement.", null) }
            }
        }.start()
    }

    fun attach(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "simple_money/people")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickContact" -> {
                        if (pending != null) {
                            result.error("busy", "A contact is already being picked.", null)
                            return@setMethodCallHandler
                        }
                        pending = result
                        try {
                            picker.launch(Intent(Intent.ACTION_PICK, Phone.CONTENT_URI))
                        } catch (error: ActivityNotFoundException) {
                            pending = null
                            result.error("unavailable", "No contacts app is available.", null)
                        }
                    }
                    "shareText" -> {
                        val text = call.argument<String>("text")
                        if (text.isNullOrBlank()) {
                            result.error("invalid", "Nothing to share.", null)
                            return@setMethodCallHandler
                        }
                        val send = Intent(Intent.ACTION_SEND)
                            .setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT, text)
                        activity.startActivity(Intent.createChooser(send, null))
                        result.success(null)
                    }
                    "shareFinancialReport" -> shareDebtStatement(call.argument<ByteArray>("bytes"), "application/pdf", result, true)
                    "shareDebtStatement" -> shareDebtStatement(call.argument<ByteArray>("bytes"), call.argument<String>("mime"), result)
                    else -> result.notImplemented()
                }
            }
    }
}
