package com.preferans.preferans

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private const val AUDIO_TAG = "TableAudio"

/** Predecoded one-shots. Never resume stale sounds after returning to the table. */
class TableAudio(context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "preferans/table_audio")
    private val pool = SoundPool.Builder().setMaxStreams(5).setAudioAttributes(
        AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
    ).build()
    private val loaded = mutableSetOf<Int>()
    private val samples: Map<String, Int>
    private var active = false

    init {
        pool.setOnLoadCompleteListener { _, id, status ->
            if (status == 0) loaded.add(id) else Log.w(AUDIO_TAG, "Sample load failed: $status")
        }
        samples = mapOf(
            "deal_a" to R.raw.felt_deal_a, "deal_b" to R.raw.felt_deal_b,
            "deal_c" to R.raw.felt_deal_c, "play_a" to R.raw.felt_play_a,
            "play_b" to R.raw.felt_play_b, "play_c" to R.raw.felt_play_c,
            "pickup" to R.raw.felt_pickup, "discard" to R.raw.felt_discard,
            "collect" to R.raw.felt_collect, "tap" to R.raw.felt_tap,
            "finish" to R.raw.felt_finish
        ).mapValues { pool.load(context, it.value, 1) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "stop" -> {
                    pool.autoPause()
                    result.success(null)
                }
                "play" -> {
                    val id = samples[call.argument<String>("name")]
                    val volume = call.argument<Double>("volume")?.toFloat()
                    if (!active || id == null || id !in loaded || volume == null ||
                        !volume.isFinite() || volume <= 0f || volume > 1f) {
                        result.success(false)
                    } else {
                        val stream = pool.play(id, volume, volume, 1, 0, 1f)
                        if (Log.isLoggable(AUDIO_TAG, Log.VERBOSE)) {
                            Log.v(AUDIO_TAG, "stream=$stream sample=$id")
                        }
                        result.success(stream != 0)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun foreground(value: Boolean) {
        active = value
        if (!active) pool.autoPause()
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pool.setOnLoadCompleteListener(null)
        pool.release()
    }
}
