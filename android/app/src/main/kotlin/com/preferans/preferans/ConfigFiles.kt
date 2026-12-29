package com.preferans.preferans

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Process
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/** The system picker grants access to one document. Never accept a path from Dart. */
class ConfigFiles(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "preferans/config-files")
    private val context = activity.applicationContext
    private val worker = Executors.newSingleThreadExecutor()
    private var current: MethodChannel.Result? = null
    private var request = 0
    private var output: ByteArray? = null

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (current != null) {
            result.error("busy", null, null)
            return
        }
        current = result
        try {
            when (call.method) {
                "read", "write" -> {
                    val mode = call.argument<String>("mode")
                    require(mode in setOf("local", "live", "nearby"))
                    val value = call.argument<String>("value")
                    val previous = call.argument<String>("previous")
                    runIO {
                        val file = AtomicFile(File(context.noBackupFilesDir, "configs-v1-$mode.json"))
                        synchronized(libraryLock) {
                            val existing = if (file.baseFile.exists()) {
                                file.openRead().use { readText(it, libraryLimit) }
                            } else null
                            if (call.method == "read") {
                                existing
                            } else if (existing != previous) {
                                false
                            } else {
                                val bytes = requireNotNull(value).toByteArray(Charsets.UTF_8)
                                require(bytes.size in 1..libraryLimit)
                                val stream = file.startWrite()
                                try {
                                    stream.write(bytes)
                                    file.finishWrite(stream)
                                } catch (e: Exception) {
                                    file.failWrite(stream)
                                    throw e
                                }
                                check(file.openRead().use { readText(it, libraryLimit) } == value)
                                true
                            }
                        }
                    }
                }
                "import" -> {
                    request = open
                    val picker = Intent(Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("*/*")
                        .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                            "application/json", "text/json", "text/plain", "application/octet-stream"))
                        .putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    activity.startActivityForResult(picker, open)
                }
                "export" -> {
                    val bytes = requireNotNull(call.arguments as? String).toByteArray(Charsets.UTF_8)
                    require(bytes.size in 1..documentLimit)
                    output = bytes
                    request = create
                    val picker = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/json")
                        .putExtra(Intent.EXTRA_TITLE, "vistokrat-settings.json")
                        .putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                        .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                    activity.startActivityForResult(picker, create)
                }
                else -> {
                    current = null
                    result.notImplemented()
                }
            }
        } catch (_: Exception) {
            finish(error = "picker")
        }
    }

    fun activityResult(code: Int, resultCode: Int, intent: Intent?): Boolean {
        if (code != open && code != create) return false
        if (current == null || request != code) return true
        request = 0
        val bytes = output
        output = null
        if (resultCode == Activity.RESULT_CANCELED) {
            finish()
            return true
        }
        val uri = intent?.data
        val extra = intent?.clipData
        if (resultCode != Activity.RESULT_OK || uri == null ||
            uri.scheme != ContentResolver.SCHEME_CONTENT || uri.authority.isNullOrEmpty() ||
            (extra != null && (extra.itemCount != 1 || extra.getItemAt(0).uri != uri))) {
            finish(error = "document")
            return true
        }
        runIO {
            val grant = if (code == open) Intent.FLAG_GRANT_READ_URI_PERMISSION
                else Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            check(context.checkUriPermission(uri, Process.myPid(), Process.myUid(), grant) ==
                PackageManager.PERMISSION_GRANTED)
            if (code == open) {
                requireNotNull(context.contentResolver.openInputStream(uri)).use {
                    readText(it, documentLimit)
                }
            } else {
                requireNotNull(context.contentResolver.openOutputStream(uri, "wt")).use {
                    it.write(requireNotNull(bytes))
                }
                true
            }
        }
        return true
    }

    private fun readText(input: InputStream, limit: Int): String {
        val bytes = ByteArrayOutputStream()
        val block = ByteArray(4096)
        while (true) {
            val count = input.read(block)
            if (count < 0) break
            require(count > 0 && bytes.size() + count <= limit)
            bytes.write(block, 0, count)
        }
        return Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes.toByteArray())).toString()
    }

    private fun runIO(task: () -> Any?) {
        worker.execute {
            try {
                val value = task()
                activity.runOnUiThread { finish(value) }
            } catch (_: Exception) {
                activity.runOnUiThread { finish(error = "document") }
            }
        }
    }

    private fun finish(value: Any? = null, error: String? = null) {
        val result = current ?: return
        current = null
        request = 0
        output = null
        if (error == null) result.success(value) else result.error(error, null, null)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdownNow()
        finish(error = "closed")
    }

    private companion object {
        const val open = 16721
        const val create = 16722
        const val documentLimit = 8192
        const val libraryLimit = 131072
        val libraryLock = Any()
    }
}
