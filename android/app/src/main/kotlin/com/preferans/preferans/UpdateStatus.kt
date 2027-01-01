package com.preferans.preferans

import java.io.DataInputStream
import java.io.File
import java.util.zip.ZipFile

internal const val RELEASES = "https://github.com/Vistokrat/mobile/releases"
internal const val MAX_STATUS_BYTES = 16384
private const val MAX_APK_BYTES = 134217728
private val supported = setOf("arm64-v8a", "x86_64")
private val version = Regex("""(?:0|[1-9][0-9]{0,8})(?:[.](?:0|[1-9][0-9]{0,8})){2}""")
private val sha = Regex("[0-9a-f]{64}")

internal class UpdateFailure(val code: String) : Exception(code)

internal fun verifyUpdate(condition: Boolean, code: String = "untrusted") {
    if (!condition) throw UpdateFailure(code)
}

internal data class UpdateApk(val sha256: String, val bytes: Int, val versionCode: Int)

internal data class UpdateStatus(
    val latest: String,
    val build: Int,
    val minimum: Int,
    val maintenance: Boolean,
    val apks: Map<String, UpdateApk>,
) {
    fun apkUrl(abi: String): String {
        verifyUpdate(abi in apks, "unsupported")
        return "$RELEASES/download/v$latest%2B$build/Vistokrat-$latest-local-$build-$abi.apk"
    }

    fun check(current: Int, name: String, code: Long, abi: String): Map<String, Any> {
        val installed = name.removeSuffix("-local")
        verifyUpdate(name.endsWith("-local") && version.matches(installed) && current > 0, "unsupported")
        val apk = apks[abi] ?: throw UpdateFailure("unsupported")
        if (build > current) {
            // Derive the ABI offset from this installation. Never accept another split's code.
            verifyUpdate(apk.versionCode > code && apk.versionCode.toLong() - build == code - current)
            val previous = installed.split('.').map { it.toInt() }
            val offered = latest.split('.').map { it.toInt() }
            val difference = previous.indices.firstOrNull { previous[it] != offered[it] }
            verifyUpdate(difference == null || offered[difference] > previous[difference])
        }
        return mapOf(
            "latest" to latest, "build" to build, "current" to current, "maintenance" to maintenance,
            "minimum" to minimum, "available" to (build > current), "required" to (minimum > current),
        )
    }

    companion object {
        fun parse(bytes: ByteArray): UpdateStatus {
            verifyUpdate(bytes.size <= MAX_STATUS_BYTES, "invalid")
            val reader = StatusReader(bytes.toString(Charsets.US_ASCII))
            var latest = ""
            var build = 0
            var minimum = 0
            var maintenance = false
            val apks = mutableMapOf<String, UpdateApk>()
            reader.fields(setOf("schema", "latest", "build", "minimum", "maintenance", "apks")) {
                when (it) {
                    "schema" -> verifyUpdate(reader.int() == 1, "invalid")
                    "latest" -> latest = reader.string(version)
                    "build" -> build = reader.int()
                    "minimum" -> minimum = reader.int()
                    "maintenance" -> maintenance = reader.boolean()
                    "apks" -> reader.fields(supported) { abi -> apks[abi] = reader.apk() }
                }
            }
            verifyUpdate(reader.ended() && minimum <= build, "invalid")
            return UpdateStatus(latest, build, minimum, maintenance, apks)
        }
    }
}

// This publisher emits only plain ASCII identifiers, versions and hashes. Accept that
// strict JSON subset, in any field order, without duplicate keys or type coercions.
private class StatusReader(private val source: String) {
    private var offset = 0
    private fun token(): String {
        val match = lexeme.matchAt(source, offset) ?: throw UpdateFailure("invalid")
        offset += match.value.length
        return match.groupValues[1]
    }

    fun fields(names: Set<String>, read: (String) -> Unit) {
        verifyUpdate(token() == "{", "invalid")
        val missing = names.toMutableSet()
        while (missing.isNotEmpty()) {
            val name = token().removeSurrounding("\"")
            verifyUpdate(missing.remove(name) && token() == ":", "invalid")
            read(name)
            verifyUpdate(token() == (if (missing.isEmpty()) "}" else ","), "invalid")
        }
    }

    fun ended() = source.substring(offset).all { it in " \t\n\r" }

    fun int(max: Int = Int.MAX_VALUE): Int =
        token().toIntOrNull()?.takeIf { it in 1..max } ?: throw UpdateFailure("invalid")

    fun string(pattern: Regex): String {
        val text = token()
        verifyUpdate(text.startsWith('"') && pattern.matches(text.removeSurrounding("\"")), "invalid")
        return text.removeSurrounding("\"")
    }

    fun boolean() = token().toBooleanStrictOrNull() ?: throw UpdateFailure("invalid")

    fun apk(): UpdateApk {
        var hash = ""
        var bytes = 0
        var code = 0
        fields(setOf("sha256", "bytes", "versionCode")) {
            when (it) {
                "sha256" -> hash = string(sha)
                "bytes" -> bytes = int(MAX_APK_BYTES)
                "versionCode" -> code = int()
            }
        }
        return UpdateApk(hash, bytes, code)
    }

    private companion object {
        val lexeme = Regex("""[ \t\r\n]*("[a-zA-Z0-9._-]{1,64}"|[1-9][0-9]{0,9}|true|false|[{}:,])""")
    }
}

private val requiredLibraries = setOf("libapp.so", "libflutter.so", "libpreferans_engine.so")

internal fun splitAbi(file: File): String {
    val required = requiredLibraries.toMutableSet()
    var abi: String? = null
    ZipFile(file).use { zip ->
        for (entry in zip.entries()) {
            if (!entry.name.startsWith("lib/") || !entry.name.endsWith(".so")) continue
            val parts = entry.name.split('/')
            verifyUpdate(parts.size == 3 && parts[1] in supported)
            if (abi == null) abi = parts[1]
            verifyUpdate(parts[1] == abi)
            if (parts[2] !in requiredLibraries) continue
            verifyUpdate(required.remove(parts[2]))
            val header = ByteArray(20)
            DataInputStream(zip.getInputStream(entry)).use { it.readFully(header) }
            val cpu = if (abi == "arm64-v8a") 183 else 62
            verifyUpdate(header.take(6) == listOf<Byte>(127, 69, 76, 70, 2, 1) &&
                header[16] == 3.toByte() && header[17] == 0.toByte() &&
                header[18] == cpu.toByte() && header[19] == 0.toByte())
        }
    }
    verifyUpdate(required.isEmpty())
    return abi ?: throw UpdateFailure("unsupported")
}
