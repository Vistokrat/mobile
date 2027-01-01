package com.preferans.preferans

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.Future

class UpdateProvider : FileProvider()

private const val APK_MIME = "application/vnd.android.package-archive"
private val updateWorker = Executors.newSingleThreadExecutor()

private fun directory(context: Context) = File(context.cacheDir, "vistokrat-updates")

private fun discard(file: File) {
    if (!file.delete() && file.exists()) Log.w("Updates", "Could not remove cached installer")
}

private fun clean(context: Context) {
    val owned = Regex("""pending-[0-9]+\.apk""")
    directory(context).listFiles()?.filter { it.isFile && owned.matches(it.name) }?.forEach(::discard)
}

class UpdateCleanup : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val pending = goAsync()
        val app = context.applicationContext
        updateWorker.execute {
            try {
                clean(app)
            } finally {
                pending.finish()
            }
        }
    }
}

@Suppress("DEPRECATION")
internal class AppUpdates(private val activity: Activity, messenger: BinaryMessenger) {
    private val app = activity.applicationContext
    private val channel = MethodChannel(messenger, "vistokrat/updates")
    private var offer: Offer? = null
    private var pending: MethodChannel.Result? = null
    private var work: Future<*>? = null
    private var installing = false
    private val main = Handler(Looper.getMainLooper())
    private val timeout = Runnable { interrupt("network") }

    private data class Offer(val status: UpdateStatus, val abi: String)

    init {
        updateWorker.execute { clean(app) }
        channel.setMethodCallHandler(::handle)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "cancel") {
            if (call.arguments != null) return result.error("invalid", null, null)
            return result.success(installing && interrupt("cancelled"))
        }
        if (pending != null) return result.error("busy", null, null)
        if (call.method == "check") offer = null
        if (call.arguments != null) return result.error("invalid", null, null)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return result.error("unsupported", null, null)
        when (call.method) {
            "check" -> run(result) { check() }
            "install" -> {
                val checked = offer ?: return result.error("invalid", null, null)
                installing = true
                run(result) { install(checked) }
            }
            else -> result.notImplemented()
        }
    }

    private fun check(): () -> Any {
        val installed = app.packageManager.getPackageInfo(app.packageName, 0)
        val name = installed.versionName ?: throw UpdateFailure("unsupported")
        verifyUpdate(name.endsWith("-local") && app.applicationInfo.splitSourceDirs.isNullOrEmpty(), "unsupported")
        val abi = splitAbi(File(app.applicationInfo.sourceDir))
        verifyUpdate(abi in Build.SUPPORTED_ABIS, "unsupported")
        val current = app.getString(R.string.vistokrat_build_number).toIntOrNull() ?: throw UpdateFailure("unsupported")
        val status = UpdateDownload.status()
        // A public build must never overwrite a configured lab server or its invite host.
        val publicBuild = app.getString(R.string.vistokrat_update_channel) == "public"
        val values = status.check(current, name, installed.code(), abi) + ("publicBuild" to publicBuild)
        return {
            if (publicBuild && values["available"] == true) offer = Offer(status, abi)
            values
        }
    }

    private fun install(checked: Offer): () -> Any {
        verifyUpdate(app.getString(R.string.vistokrat_update_channel) == "public", "unsupported")
        val pm = app.packageManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !pm.canRequestPackageInstalls()) {
            return {
                launch(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + app.packageName)))
                "permission"
            }
        }
        clean(app)
        val dir = directory(app)
        if (!dir.mkdirs() && !dir.isDirectory) throw IOException()
        val apk = File.createTempFile("pending-", ".apk", dir)
        try {
            UpdateDownload.apk(checked.status, checked.abi, apk)
            validate(apk, checked)
            val uri = FileProvider.getUriForFile(app, app.packageName + ".updates", apk)
            val intent = Intent(Intent.ACTION_VIEW).setDataAndType(uri, APK_MIME)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val installer = pm.queryIntentActivities(intent,
                PackageManager.MATCH_DEFAULT_ONLY or PackageManager.MATCH_SYSTEM_ONLY)
                .firstOrNull { it.activityInfo.exported } ?: throw UpdateFailure("unsupported")
            intent.setClassName(installer.activityInfo.packageName, installer.activityInfo.name)
            return {
                try {
                    launch(intent)
                    "installer"
                } catch (e: Exception) {
                    updateWorker.execute { discard(apk) }
                    throw e
                }
            }
        } catch (e: Exception) {
            discard(apk)
            throw e
        }
    }

    private fun launch(intent: Intent) {
        verifyUpdate(!activity.isFinishing && !activity.isDestroyed && activity.hasWindowFocus(), "unsupported")
        activity.startActivity(intent)
    }

    private fun PackageInfo.code() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) longVersionCode else versionCode.toLong()

    private fun PackageInfo.signers() =
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) signingInfo?.apkContentsSigners else signatures)
            ?.toSet().orEmpty()

    private fun validate(file: File, checked: Offer) {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else PackageManager.GET_SIGNATURES
        val pm = app.packageManager
        val installed = pm.getPackageInfo(app.packageName, flags)
        val apk = pm.getPackageArchiveInfo(file.absolutePath, flags) ?: throw UpdateFailure("untrusted")
        val status = checked.status
        val signers = installed.signers()
        verifyUpdate(signers.isNotEmpty() && signers == apk.signers())
        verifyUpdate(apk.packageName == installed.packageName && apk.versionName == status.latest + "-local")
        verifyUpdate(apk.code() == status.apks.getValue(checked.abi).versionCode.toLong() &&
            apk.code() > installed.code())
        val minSdk = apk.applicationInfo?.minSdkVersion ?: throw UpdateFailure("untrusted")
        verifyUpdate(minSdk in 1..Build.VERSION.SDK_INT, "unsupported")
        verifyUpdate(splitAbi(file) == checked.abi && checked.abi in Build.SUPPORTED_ABIS, "unsupported")
    }

    // Only the main looper can publish an offer, reply to Dart or launch an activity.
    private fun run(result: MethodChannel.Result, task: () -> (() -> Any)) {
        pending = result
        main.postDelayed(timeout, if (installing) UpdateDownload.APK_TIMEOUT_MS else UpdateDownload.STATUS_TIMEOUT_MS)
        work = updateWorker.submit {
            val outcome = try {
                Result.success(task())
            } catch (e: Exception) {
                Result.failure(e)
            }
            main.post {
                if (pending !== result) return@post
                main.removeCallbacks(timeout)
                pending = null
                work = null
                installing = false
                try {
                    result.success(outcome.getOrThrow().invoke())
                } catch (e: Exception) {
                    val code = when (e) {
                        is UpdateFailure -> e.code
                        is IOException -> "network"
                        else -> "unsupported"
                    }
                    if (code == "untrusted" || code == "invalid") offer = null
                    result.error(code, null, null)
                }
            }
        }
    }

    private fun interrupt(code: String): Boolean {
        val result = pending ?: return false
        pending = null
        main.removeCallbacks(timeout)
        work?.cancel(true)
        work = null
        if (installing) updateWorker.execute { clean(app) }
        installing = false
        result.error(code, null, null)
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        interrupt("unsupported")
        offer = null
    }
}
