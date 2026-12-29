package com.preferans.preferans

import android.Manifest.permission
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothServerSocket
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.Closeable
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.CountDownLatch

/** All session ownership and Dart events are confined to the Android main looper. */
@SuppressLint("MissingPermission")
@Suppress("DEPRECATION")
internal class BluetoothTable(private val activity: Activity, messenger: BinaryMessenger) {
    private companion object {
        val SERVICE: UUID = UUID.fromString("6d5f79a6-17c8-4c96-bf14-e724288b5b19")
        const val MAX_FRAME = 1 shl 20
        // Guests only send a handshake or a single action. Larger snapshots
        // (including the public score sheet) travel in the opposite direction.
        const val MAX_GUEST_FRAME = 1024
        const val MAX_GUESTS = 5
    }

    private val channel = MethodChannel(messenger, "preferans/nearby")
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newCachedThreadPool()
    // Read the installed package on an IO worker once per activity, never on a frame.
    private val stamp by lazy { BuildStamp.load(activity.applicationContext) }
    private var disposed = false
    private var registered = false
    private var requestId = 18400
    private var session: Session? = null

    private class Session(val mode: String, val peer: String?, val adapter: BluetoothAdapter) {
        var permissionRequest = -1
        var enableRequest = -1
        var visibilityRequest = -1
        var scanning = false
        var scanStarted = false
        val candidates = mutableSetOf<String>()
        var pairedQueries = 0
        var active = false
        var listener: BluetoothServerSocket? = null
        var awaitingBond = false
        var connecting: BluetoothSocket? = null
        val links = mutableMapOf<String, Link>()
    }

    private class Link(val socket: BluetoothSocket) : Closeable {
        var verified = false
        var receivedGreeting = false
        val writer = ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS, ArrayBlockingQueue<Runnable>(16))
        override fun close() {
            writer.shutdownNow()
            socket.close()
        }
    }

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val s = session ?: return
            guarded(s) {
                when (intent.action) {
                    BluetoothDevice.ACTION_FOUND -> if (s.scanning) {
                        intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)?.let { device(s, it) }
                    }
                    BluetoothDevice.ACTION_UUID -> if (s.mode == "scan") {
                        val d = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                        if (d != null && d.address in s.candidates) {
                            val ids = intent.getParcelableArrayExtra(BluetoothDevice.EXTRA_UUID)
                            val found = ids?.any { (it as? android.os.ParcelUuid)?.uuid == SERVICE } == true
                            emit(if (found) "service" else "noService", "peer" to d.address)
                        }
                    }
                    BluetoothAdapter.ACTION_DISCOVERY_STARTED -> if (s.scanning) s.scanStarted = true
                    BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> if (s.scanning && s.scanStarted &&
                        !s.adapter.isDiscovering) finishScan(s)
                    BluetoothDevice.ACTION_BOND_STATE_CHANGED -> if (s.awaitingBond) {
                        val d = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                        if (d != null && d.address == s.peer) {
                            when (d.bondState) {
                                BluetoothDevice.BOND_BONDED -> openPaired(s, d, fresh = true)
                                BluetoothDevice.BOND_NONE -> fail(s, "Сопряжение отменено. Выберите стол ещё раз.")
                            }
                        }
                    }
                    BluetoothAdapter.ACTION_STATE_CHANGED -> if (s.active) {
                        when (s.adapter.state) {
                            BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF ->
                                fail(s, "Соединение Bluetooth прервалось. Проверьте Bluetooth и повторите вход.")
                            BluetoothAdapter.STATE_TURNING_ON, BluetoothAdapter.STATE_ON -> Unit
                        }
                    }
                }
            }
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            val peer = args?.get("peer") as? String
            if (call.method !in setOf("host", "visible", "scan", "connect", "send", "drop", "stop")) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(null)
            if (disposed) return@setMethodCallHandler
            when (call.method) {
                "host", "scan", "connect" -> start(call.method, peer)
                "visible" -> {
                    val s = session ?: return@setMethodCallHandler
                    if (s.mode == "host" && s.listener != null && s.visibilityRequest == -1) {
                        try {
                            requestVisibility(s)
                        } catch (_: Exception) {
                            s.visibilityRequest = -1
                            emit("visibilityDenied")
                        }
                    }
                }
                "send" -> send(peer, args?.get("data") as? String)
                "drop" -> {
                    val s = session ?: return@setMethodCallHandler
                    if (peer != null) {
                        s.links[peer]?.let { lost(s, peer, it) }
                        if (s.peer == peer && s.connecting != null) stop()
                    }
                }
                "stop" -> stop()
            }
        }
    }

    private fun emit(kind: String, vararg fields: Pair<String, String>) {
        if (!disposed) channel.invokeMethod("event", mapOf("kind" to kind, *fields))
    }

    private fun device(s: Session, d: BluetoothDevice, paired: Boolean = false) {
        if (!s.candidates.add(d.address)) return
        val known = d.bondState == BluetoothDevice.BOND_BONDED
        val kind = d.bluetoothClass
        val phone = !known && (kind?.majorDeviceClass == BluetoothClass.Device.Major.PHONE ||
                kind?.deviceClass == BluetoothClass.Device.COMPUTER_HANDHELD_PC_PDA ||
                kind?.deviceClass == BluetoothClass.Device.COMPUTER_PALM_SIZE_PC_PDA)
        emit("device", "peer" to d.address, "name" to (d.name ?: "Устройство рядом"),
            "fresh" to if (phone) "phone" else "")
        // Even SDP can provoke system pairing on some Android stacks. Never
        // probe an unknown phone. A cached UUID is only a discovery hint.
        if (d.uuids?.any { it.uuid == SERVICE } == true) {
            emit("service", "peer" to d.address)
        }
        if (paired && known && s.pairedQueries++ < 12) {
            try {
                d.fetchUuidsWithSdp()
            } catch (_: IllegalStateException) {
                // Discovery can be busy on older radios. Keep manual selection.
                emit("discoveryBusy")
            }
        }
    }

    private fun fail(s: Session, message: String) {
        if (session !== s) return
        stop()
        emit("error", "message" to message)
    }

    private inline fun guarded(s: Session, task: () -> Unit) {
        if (session !== s) return
        try {
            task()
        } catch (_: SecurityException) {
            fail(s, "Разрешите доступ к устройствам поблизости и повторите.")
        } catch (_: Exception) {
            fail(s, "Не удалось запустить Bluetooth. Попробуйте ещё раз.")
        }
    }

    private fun permissions(s: Session): List<String> {
        val required = if (Build.VERSION.SDK_INT >= 31) {
            mutableListOf(permission.BLUETOOTH_SCAN, permission.BLUETOOTH_CONNECT).apply {
                if (s.mode == "host") add(permission.BLUETOOTH_ADVERTISE)
            }
        } else if (s.mode == "scan") listOf(permission.ACCESS_FINE_LOCATION) else emptyList()
        return required.filter { activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
    }

    private fun start(mode: String, peer: String?) {
        if (mode == "connect" && (peer == null || !BluetoothAdapter.checkBluetoothAddress(peer))) {
            emit("error", "message" to "Выберите телефон из списка.")
            return
        }
        stop()
        val adapter = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        if (adapter == null) {
            emit("error", "message" to "На этом телефоне Bluetooth недоступен.")
            return
        }
        val s = Session(mode, peer, adapter)
        session = s
        guarded(s) {
            val missing = permissions(s)
            if (missing.isNotEmpty()) {
                s.permissionRequest = ++requestId
                activity.requestPermissions(missing.toTypedArray(), s.permissionRequest)
            } else enable(s)
        }
    }

    fun permissionsResult(code: Int) {
        val s = session ?: return
        if (code < 0 || code != s.permissionRequest) return
        s.permissionRequest = -1
        guarded(s) {
            if (permissions(s).isEmpty()) enable(s)
            else fail(s, if (Build.VERSION.SDK_INT >= 31) "Разрешите доступ к устройствам поблизости."
                else "Для поиска по Bluetooth разрешите доступ к местоположению.")
        }
    }

    private fun enable(s: Session) {
        if (!s.adapter.isEnabled) {
            s.enableRequest = ++requestId
            activity.startActivityForResult(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), s.enableRequest)
        } else ready(s)
    }

    fun activityResult(code: Int, result: Int) {
        val s = session ?: return
        if (code < 0) return
        guarded(s) {
            when (code) {
                s.enableRequest -> {
                    s.enableRequest = -1
                    if (result == Activity.RESULT_OK && s.adapter.isEnabled) ready(s)
                    else fail(s, "Включите Bluetooth, чтобы играть рядом.")
                }
                s.visibilityRequest -> {
                    s.visibilityRequest = -1
                    if (s.listener != null) emit(if (result > 0) "hosting" else "visibilityDenied")
                    else if (result > 0) host(s)
                    else fail(s, "Разрешите другим игрокам найти ваш телефон.")
                }
            }
        }
    }

    private fun requestVisibility(s: Session) {
        s.visibilityRequest = ++requestId
        val intent = Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
            .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 180)
        activity.startActivityForResult(intent, s.visibilityRequest)
    }

    private fun ready(s: Session) {
        val filter = IntentFilter().apply {
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            if (s.mode == "connect") addAction(BluetoothDevice.ACTION_BOND_STATE_CHANGED)
            if (s.mode == "scan") {
                addAction(BluetoothDevice.ACTION_FOUND)
                addAction(BluetoothDevice.ACTION_UUID)
                addAction(BluetoothAdapter.ACTION_DISCOVERY_STARTED)
                addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
            }
        }
        if (Build.VERSION.SDK_INT >= 33) {
            activity.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else activity.registerReceiver(receiver, filter)
        registered = true
        s.active = true
        when (s.mode) {
            "host" -> requestVisibility(s)
            "scan" -> {
                s.adapter.bondedDevices.forEach { device(s, it, paired = true) }
                s.scanning = s.adapter.startDiscovery()
                if (!s.scanning) {
                    emit("scanDone")
                    emit("error", "message" to "Поиск не запустился. Проверьте Bluetooth и попробуйте снова.")
                } else main.postDelayed({
                    if (session === s && s.scanning) guarded(s) {
                        s.adapter.cancelDiscovery()
                        finishScan(s)
                    }
                }, 24000L)
            }
            "connect" -> connect(s)
        }
    }

    private fun finishScan(s: Session) {
        s.scanning = false
        emit("scanDone")
    }

    private fun host(s: Session) {
        io.execute {
            try {
                val server = s.adapter.listenUsingRfcommWithServiceRecord("Preferans", SERVICE)
                main.post {
                    if (session !== s) {
                        closeQuietly(server)
                    } else {
                        s.listener = server
                        emit("hosting")
                        io.execute { acceptLoop(s, server) }
                    }
                }
            } catch (_: Exception) {
                main.post { fail(s, "Не удалось открыть стол по Bluetooth.") }
            }
        }
    }

    private fun acceptLoop(s: Session, server: BluetoothServerSocket) {
        try {
            while (true) {
                val socket = server.accept()
                main.post { attach(s, socket) }
            }
        } catch (_: Exception) {
            // Closing the server on purpose also wakes accept(). Only a live session reports an error.
            main.post { fail(s, "Стол больше не принимает игроков. Создайте стол заново.") }
        }
    }

    private fun connect(s: Session) {
        s.adapter.cancelDiscovery()
        val remote = s.adapter.getRemoteDevice(requireNotNull(s.peer))
        // Pair only the selected peer, in Android's own UI. A fresh RFCOMM
        // socket opened during bonding can disappear when Android switches links.
        if (remote.bondState == BluetoothDevice.BOND_BONDED) {
            openPaired(s, remote, fresh = false)
            return
        }
        s.awaitingBond = true
        if (remote.bondState == BluetoothDevice.BOND_NONE && !remote.createBond()) {
            when (remote.bondState) {
                BluetoothDevice.BOND_BONDED -> openPaired(s, remote, fresh = true)
                BluetoothDevice.BOND_NONE -> fail(s, "Не удалось начать сопряжение. Выберите стол ещё раз.")
            }
        }
        main.postDelayed({
            if (session === s && s.awaitingBond) guarded(s) {
                if (remote.bondState == BluetoothDevice.BOND_BONDED) openPaired(s, remote, fresh = true)
                else fail(s, "Сопряжение не завершено. Подтвердите его на обоих телефонах.")
            }
        }, 60000L)
    }

    private fun openPaired(s: Session, remote: BluetoothDevice, fresh: Boolean) {
        s.awaitingBond = false
        if (remote.bondState != BluetoothDevice.BOND_BONDED) {
            fail(s, "Сопряжение прервано. Выберите стол ещё раз.")
            return
        }
        val socket = remote.createRfcommSocketToServiceRecord(SERVICE)
        s.connecting = socket
        io.execute {
            try {
                socket.connect()
                main.post {
                    if (session === s) s.connecting = null
                    attach(s, socket)
                }
            } catch (_: Exception) {
                main.post {
                    if (session === s && s.connecting === socket) {
                        s.connecting = null
                        closeQuietly(socket)
                        if (fresh) {
                            // One retry on a newly confirmed bond, never on a refusal.
                            main.postDelayed({ guarded(s) { openPaired(s, remote, fresh = false) } }, 800L)
                        } else fail(s, "Стол не отвечает. Проверьте, что он открыт на другом телефоне.")
                    }
                }
            }
        }
        main.postDelayed({
            if (session === s && s.connecting === socket) fail(s, "Телефон не ответил. Подключитесь ещё раз.")
        }, 60000L)
    }

    private fun attach(s: Session, socket: BluetoothSocket) {
        if (session !== s || s.links.size >= MAX_GUESTS) {
            closeQuietly(socket)
            return
        }
        try {
            val remote = socket.remoteDevice
            val peer = remote.address
            if (s.links.containsKey(peer) || (s.peer != null && peer != s.peer)) {
                closeQuietly(socket)
                return
            }
            val name = remote.name ?: "Игрок рядом"
            val link = Link(socket)
            s.links[peer] = link
            if (s.mode == "connect") emit("checking", "peer" to peer)
            main.postDelayed({
                if (!link.verified) lost(s, peer, link)
            }, 12000L)
            io.execute { readLoop(s, peer, link, name) }
        } catch (_: SecurityException) {
            closeQuietly(socket)
            fail(s, "Для игры нужен доступ к устройствам поблизости.")
        }
    }

    private fun readLoop(s: Session, peer: String, link: Link, name: String) {
        try {
            val input = DataInputStream(link.socket.inputStream)
            stamp.verifyPeer(input, DataOutputStream(link.socket.outputStream), s.mode == "host")
            main.post {
                if (session !== s || s.links[peer] !== link) return@post
                link.verified = true
                emit("connected", "peer" to peer, "name" to name)
                if (s.mode == "host") main.postDelayed({
                    if (!link.receivedGreeting) lost(s, peer, link)
                }, 15000L)
            }
            val limit = if (s.mode == "host") MAX_GUEST_FRAME else MAX_FRAME
            while (true) {
                val length = input.readInt()
                if (length !in 1..limit) throw IOException("Frame outside limits")
                val bytes = ByteArray(length)
                input.readFully(bytes)
                val data = bytes.decodeToString(throwOnInvalidSequence = true)
                // Keep one message in flight per peer. Never wait on the UI thread.
                val handled = CountDownLatch(1)
                main.post {
                    if (disposed || session !== s || s.links[peer] !== link) {
                        handled.countDown()
                        return@post
                    }
                    link.receivedGreeting = true
                    val event = mapOf("kind" to "data", "peer" to peer, "data" to data)
                    channel.invokeMethod("event", event, object : MethodChannel.Result {
                        override fun success(result: Any?) = handled.countDown()
                        override fun error(code: String, message: String?, details: Any?) = reject()
                        override fun notImplemented() = reject()
                        private fun reject() {
                            lost(s, peer, link)
                            handled.countDown()
                        }
                    })
                }
                if (!handled.await(30, TimeUnit.SECONDS)) throw IOException("Table did not respond")
            }
        } catch (_: Exception) {
            main.post { lost(s, peer, link) }
        }
    }

    private fun send(peer: String?, data: String?) {
        val s = session
        val link = if (peer != null) s?.links?.get(peer) else null
        if (peer == null || s == null || link == null || !link.verified) {
            if (peer != null) emit("lost", "peer" to peer)
            return
        }
        if (data.isNullOrEmpty() || data.length > MAX_FRAME) {
            lost(s, peer, link)
            return
        }
        try {
            link.writer.execute {
                try {
                    val bytes = data.toByteArray(Charsets.UTF_8)
                    if (bytes.size > MAX_FRAME) throw IOException("Frame too large")
                    val output = DataOutputStream(link.socket.outputStream)
                    output.writeInt(bytes.size)
                    output.write(bytes)
                    output.flush()
                } catch (_: Exception) {
                    main.post { lost(s, peer, link) }
                }
            }
        } catch (_: RejectedExecutionException) {
            lost(s, peer, link)
        }
    }

    private fun lost(s: Session, peer: String, link: Link) {
        if (session !== s || s.links[peer] !== link) return
        s.links.remove(peer)
        closeQuietly(link)
        emit(if (link.verified) "lost" else "unverified", "peer" to peer)
    }

    private fun closeQuietly(resource: Closeable?) {
        try {
            resource?.close()
        } catch (_: IOException) {
            // A disconnected socket may already have been closed by Android.
        }
    }

    private fun stop() {
        val s = session ?: return
        session = null
        if (registered) {
            activity.unregisterReceiver(receiver)
            registered = false
        }
        if (s.scanning) {
            try {
                s.adapter.cancelDiscovery()
            } catch (_: SecurityException) {
                // Permissions were revoked; release our own resources below.
            }
        }
        closeQuietly(s.listener)
        closeQuietly(s.connecting)
        s.links.values.forEach(::closeQuietly)
        s.links.clear()
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        stop()
        io.shutdownNow()
    }
}
