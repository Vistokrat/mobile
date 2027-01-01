package com.preferans.preferans

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.io.OutputStream
import java.net.URI
import java.security.DigestOutputStream
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection

internal object UpdateDownload {
    const val STATUS_TIMEOUT_MS = 8000L
    const val APK_TIMEOUT_MS = 180000L
    private val hosts = setOf("github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com")
    private const val MAX_REDIRECTS = 4
    private const val MAX_LOCATION = 8192
    private const val SOCKET_TIMEOUT_MS = 5000

    fun status(): UpdateStatus {
        val bytes = ByteArrayOutputStream()
        fetch("$RELEASES/latest/download/status.json", bytes, MAX_STATUS_BYTES, STATUS_TIMEOUT_MS)
        return UpdateStatus.parse(bytes.toByteArray())
    }

    fun apk(status: UpdateStatus, abi: String, target: File) {
        val offer = status.apks.getValue(abi)
        val hash = MessageDigest.getInstance("SHA-256")
        DigestOutputStream(target.outputStream(), hash).use {
            val count = fetch(status.apkUrl(abi), it, offer.bytes, APK_TIMEOUT_MS)
            verifyUpdate(count == offer.bytes)
        }
        verifyUpdate(hash.digest().joinToString("") { "%02x".format(it) } == offer.sha256)
    }

    fun redirect(from: URI, location: String): URI {
        verifyUpdate(location.length in 1..MAX_LOCATION)
        val next = try {
            from.resolve(location)
        } catch (_: IllegalArgumentException) {
            throw UpdateFailure("untrusted")
        }
        verifyUpdate(next.scheme == "https" && next.host in hosts && next.rawUserInfo == null &&
            next.port in setOf(-1, 443) && next.rawFragment == null)
        return next
    }

    private fun fetch(url: String, output: OutputStream, limit: Int, timeoutMs: Long): Int {
        val deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(timeoutMs)
        fun remaining(): Int {
            val left = TimeUnit.NANOSECONDS.toMillis(deadline - System.nanoTime())
            if (Thread.currentThread().isInterrupted || left <= 0) throw InterruptedIOException()
            return minOf(SOCKET_TIMEOUT_MS.toLong(), left).toInt()
        }

        var uri = URI(url)
        for (hop in 0..MAX_REDIRECTS) {
            val connection = uri.toURL().openConnection() as HttpsURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.useCaches = false
                connection.connectTimeout = remaining()
                connection.readTimeout = remaining()
                connection.setRequestProperty("Accept-Encoding", "identity")
                connection.setRequestProperty("Cache-Control", "no-cache")
                when (connection.responseCode) {
                    301, 302, 303, 307, 308 -> {
                        uri = redirect(uri, connection.getHeaderField("Location") ?: throw UpdateFailure("untrusted"))
                        continue
                    }
                    200 -> Unit
                    else -> throw IOException()
                }
                val length = connection.contentLengthLong
                verifyUpdate(length in -1L..limit.toLong(), "invalid")
                verifyUpdate(connection.contentEncoding.let { it == null || it.equals("identity", true) })
                connection.inputStream.use { input ->
                    val buffer = ByteArray(32768)
                    var count = 0
                    while (true) {
                        remaining()
                        val size = input.read(buffer)
                        remaining()
                        if (size == -1) break
                        verifyUpdate(size > 0 && size <= limit - count, "invalid")
                        output.write(buffer, 0, size)
                        count += size
                    }
                    verifyUpdate(length < 0 || count.toLong() == length)
                    return count
                }
            } finally {
                connection.disconnect()
            }
        }
        throw UpdateFailure("untrusted")
    }
}
