package com.preferans.preferans

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var table: BluetoothTable? = null
    private var audio: TableAudio? = null
    private var seat: OnlineSeat? = null
    private var profile: OnlineSeat? = null
    private var configFiles: ConfigFiles? = null
    private var invites: RoomInvites? = null
    private var updates: AppUpdates? = null
    private var cover: View? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        acceptInvite(intent)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptInvite(intent)
    }

    private fun acceptInvite(source: Intent?) {
        if (source?.action != Intent.ACTION_VIEW) return
        val raw = source.dataString
        source.data = null
        invites?.receive(raw)
    }

    private fun disposeOnline() {
        updates?.dispose()
        updates = null
        configFiles?.dispose()
        configFiles = null
        invites?.dispose()
        invites = null
        profile?.dispose()
        profile = null
    }

    // Some launchers show the live surface while entering Overview, before
    // displaying Android's saved thumbnail. Cover that surface while paused.
    private fun coverTable() {
        if (cover == null) {
            val panel = layoutInflater.inflate(
                R.layout.private_table, findViewById<ViewGroup>(android.R.id.content), false)
            addContentView(panel, ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            cover = panel
        }
    }

    private fun revealTable() {
        cover?.let { (it.parent as? ViewGroup)?.removeView(it) }
        cover = null
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) revealTable() else if (!isInMultiWindowMode) coverTable()
    }

    override fun onPause() {
        audio?.foreground(false)
        if (!isInMultiWindowMode) coverTable()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        audio?.foreground(true)
        revealTable()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        disposeOnline()
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        updates = AppUpdates(this, messenger)
        configFiles = ConfigFiles(this, messenger)
        invites = RoomInvites(this, messenger)
        profile = OnlineSeat(applicationContext, messenger, profile = true)
        seat?.dispose()
        seat = OnlineSeat(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        audio?.dispose()
        audio = runCatching { TableAudio(this, flutterEngine.dartExecutor.binaryMessenger) }
            .onFailure { android.util.Log.w("TableAudio", "Audio unavailable", it) }
            .getOrNull()
        table?.dispose()
        table = BluetoothTable(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        table?.permissionsResult(requestCode)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (configFiles?.activityResult(requestCode, resultCode, data) == true) return
        table?.activityResult(requestCode, resultCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        disposeOnline()
        seat?.dispose()
        seat = null
        audio?.dispose()
        audio = null
        table?.dispose()
        table = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        disposeOnline()
        seat?.dispose()
        seat = null
        audio?.dispose()
        audio = null
        table?.dispose()
        table = null
        super.onDestroy()
    }
}
