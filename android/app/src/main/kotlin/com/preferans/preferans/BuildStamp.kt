package com.preferans.preferans

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.zip.ZipFile

private const val MAGIC = 0x50524601 // PRF, revision 1. Outside the old frame length limit.
private const val HOST = 1
private const val GUEST = 2
private const val ARM64 = 2
private const val X64 = 4
private const val SIZE = 32
private val random = SecureRandom()

private fun sha() = MessageDigest.getInstance("SHA-256")

private fun MessageDigest.consume(source: InputStream) {
    source.use {
        val buffer = ByteArray(64 * 1024)
        while (true) {
            val count = it.read(buffer)
            if (count < 0) break
            update(buffer, 0, count)
        }
    }
}

private fun ensureStamp(valid: Boolean) {
    if (!valid) throw IOException("Incompatible game build")
}

internal data class BuildStamp(
    val abi: Int,
    val release: ByteArray,
    val apk: ByteArray,
) {
    companion object {
        fun read(file: File, packageName: String, version: String, code: Long, signer: ByteArray): BuildStamp {
            ensureStamp(version.isNotEmpty() && signer.isNotEmpty())
            val dex = sha()
            val abi = ZipFile(file).use { zip ->
                val entries = zip.entries().asSequence().toList()
                val path = entries.singleOrNull { it.name.endsWith("/libapp.so") }?.name
                val platform = when (path) {
                    "lib/arm64-v8a/libapp.so" -> ARM64
                    "lib/x86_64/libapp.so" -> X64
                    else -> throw IOException("Unsupported APK layout")
                }
                val files = entries.filter { it.name.matches(Regex("classes[0-9]*[.]dex")) }
                    .sortedBy { it.name }
                ensureStamp(files.isNotEmpty() && files.first().name == "classes.dex")
                for (entry in files) dex.consume(zip.getInputStream(entry))
                platform
            }
            // Flutter release APKs use a per-ABI offset (2013 and 4013 are build 13).
            val build = code - abi * 1000L
            ensureStamp(build > 0)
            val common = sha().apply {
                update("$packageName\u0000$version\u0000$build\u0000".toByteArray(Charsets.UTF_8))
                update(sha().digest(signer))
                update(dex.digest())
            }.digest()
            val whole = sha().apply { consume(file.inputStream()) }.digest()
            return BuildStamp(abi, common, whole)
        }
    }
}

/**
 * Offline consistency check between cooperating installations. Fresh nonces
 * prevent replay of a recorded reply. A peer can lie about its build, so this
 * is not remote attestation. The socket owner supplies the handshake deadline.
 */
@Throws(IOException::class)
internal fun BuildStamp.verifyPeer(input: DataInputStream, output: DataOutputStream, host: Boolean) {
    val me = if (host) HOST else GUEST
    val peer = if (host) GUEST else HOST
    val nonce = ByteArray(SIZE).also(random::nextBytes)
    output.writeInt(MAGIC)
    output.writeByte(me)
    output.writeByte(abi)
    output.write(nonce)
    output.flush()
    ensureStamp(input.readInt() == MAGIC && input.readUnsignedByte() == peer)
    val other = input.readUnsignedByte()
    ensureStamp(other == ARM64 || other == X64)
    val remote = ByteArray(SIZE).also(input::readFully)
    ensureStamp(!MessageDigest.isEqual(nonce, remote))

    fun response(role: Int): ByteArray = sha().apply {
        update("Preferans/BT/1".toByteArray(Charsets.US_ASCII))
        update(role.toByte())
        update((if (host) abi else other).toByte())
        update((if (host) other else abi).toByte())
        update(if (host) nonce else remote)
        update(if (host) remote else nonce)
        update(release)
        if (abi == other) update(apk)
    }.digest()

    fun send() {
        output.write(response(me))
        output.flush()
    }
    if (!host) send()
    val received = ByteArray(SIZE).also(input::readFully)
    ensureStamp(MessageDigest.isEqual(received, response(peer)))
    if (host) send()
}
