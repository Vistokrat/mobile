package com.preferans.preferans

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

internal class RoomInvites(activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "preferans/room-invites")
    private val host = activity.getString(R.string.invite_host)
    private val local = "vistokrat://join/"
    private val prefix = if (host == "vistokrat.invalid") local else "https://$host/join/"
    private val ticket = Regex("[A-Za-z0-9_-]{20,128}")
    private var pending: String? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> {
                    val code = pending
                    pending = null
                    result.success(code)
                }
                "share" -> {
                    val code = call.arguments as? String
                    if (code == null || !ticket.matches(code)) {
                        result.error("invalid", "Invalid invitation", null)
                    } else {
                        try {
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, "Сыграем в преферанс?\n$prefix$code")
                            }
                            activity.startActivity(Intent.createChooser(send, "Пригласить за стол"))
                            result.success(null)
                        } catch (_: android.content.ActivityNotFoundException) {
                            result.error("unavailable", "No sharing application", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    // Only the capability crosses into Dart. No server, file path or other
    // action can be selected by a URI. The ticket is never persisted here.
    fun receive(uri: String?) {
        if (uri == null || uri.length > 420) return
        val code = when {
            uri.startsWith(prefix) -> uri.substring(prefix.length)
            uri.startsWith(local) -> uri.substring(local.length)
            else -> return
        }
        if (!ticket.matches(code)) return
        pending = code
        channel.invokeMethod("available", null)
    }

    fun dispose() {
        pending = null
        channel.setMethodCallHandler(null)
    }
}
