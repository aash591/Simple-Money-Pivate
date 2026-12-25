package com.aash591.SimpleMoney

import android.net.Uri
import androidx.core.content.FileProvider

/** A PNG deliberately offered as a document, not a media attachment. */
class DebtStatementFileProvider : FileProvider() {
    override fun getType(uri: Uri): String = "application/octet-stream"
}
