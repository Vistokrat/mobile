package com.preferans.preferans

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.io.IOException

/** Call once on a worker thread. These installations use one signed, ABI-specific APK. */
@Suppress("DEPRECATION")
@Throws(IOException::class)
internal fun BuildStamp.Companion.load(context: Context): BuildStamp {
    try {
        val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        val flags = if (modern) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val info = context.packageManager.getPackageInfo(context.packageName, flags)
        val signers = if (modern) info.signingInfo?.apkContentsSigners else info.signatures
        val signer = signers?.singleOrNull() ?: throw IOException("Single signer required")
        val version = info.versionName ?: throw IOException("Missing game version")
        val code = if (modern) info.longVersionCode else info.versionCode.toLong()
        val app = context.applicationInfo
        if (!app.splitSourceDirs.isNullOrEmpty()) throw IOException("Unsupported extra APKs")
        return read(File(app.sourceDir), context.packageName, version, code, signer.toByteArray())
    } catch (e: PackageManager.NameNotFoundException) {
        throw IOException("Package unavailable", e)
    } catch (e: RuntimeException) {
        throw IOException("Could not check the local installation", e)
    }
}
