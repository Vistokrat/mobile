package com.preferans.preferans

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** One private reservation, bound to this installation. No hands or pending moves. */
internal class OnlineSeat(context: Context, messenger: BinaryMessenger, profile: Boolean = false) {
    private val purpose = if (profile) "profile" else "seat"
    private val alias = "preferans.online.$purpose.v1"
    private val file = AtomicFile(File(context.noBackupFilesDir, "online-$purpose-v1"))
    private val channel = MethodChannel(
        messenger, "preferans/online-$purpose", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue()
    )

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "version", "release" -> {
                        @Suppress("DEPRECATION")
                        val installed = context.packageManager.getPackageInfo(context.packageName, 0)
                        val name = installed.versionName ?: throw IOException()
                        val build = context.getString(R.string.vistokrat_build_number)
                        result.success(if (call.method == "release") "$name+$build" else name)
                    }
                    "restore" -> result.success(read())
                    "remember" -> {
                        val value = call.arguments as? String ?: throw IOException()
                        write(value.toByteArray(Charsets.UTF_8))
                        result.success(null)
                    }
                    "forget" -> {
                        file.delete()
                        if (file.baseFile.exists()) throw IOException()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                // Never send platform details, the payload or key material to diagnostics.
                result.error("seat_unavailable", "Online seat storage unavailable", null)
            }
        }
    }

    private fun key(create: Boolean): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = store.getKey(alias, null) as? SecretKey
        if (existing != null) return existing
        if (!create) throw IOException()
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return generator.generateKey()
    }

    private fun write(bytes: ByteArray) {
        require(bytes.size in 1..MAX_SIZE)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        val encrypted = cipher.doFinal(bytes)
        require(cipher.iv.size == IV_SIZE)
        val stream = file.startWrite()
        try {
            stream.write(cipher.iv)
            stream.write(encrypted)
            file.finishWrite(stream)
        } catch (e: Exception) {
            file.failWrite(stream)
            throw e
        }
    }

    private fun read(): String? {
        val input = try {
            file.openRead()
        } catch (e: java.io.FileNotFoundException) {
            if (file.baseFile.exists()) throw e
            return null
        }
        val bytes = input.use {
            require(it.channel.size() in (IV_SIZE + 17L)..(MAX_SIZE + IV_SIZE + 16L))
            it.readBytes()
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, IV_SIZE))
        return String(cipher.doFinal(bytes, IV_SIZE, bytes.size - IV_SIZE), Charsets.UTF_8)
    }

    fun dispose() = channel.setMethodCallHandler(null)

    private companion object {
        const val IV_SIZE = 12
        const val MAX_SIZE = 4096
    }
}
