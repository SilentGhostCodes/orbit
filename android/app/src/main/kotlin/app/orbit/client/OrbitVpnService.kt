package app.orbit.client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.TrafficStats
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.os.Process
import libXray.DialerController
import libXray.LibXray
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors

/**
 * The tunnel. Android hands packets to the TUN descriptor, and Xray-core reads it itself through
 * its tun inbound (`env: {"xray.tun.fd": …}`), so the whole VPN is one Xray instance. Xray's own
 * sockets are protected from the tunnel through [Protector].
 */
class OrbitVpnService : VpnService() {
    private val worker = Executors.newSingleThreadExecutor()
    private var tun: ParcelFileDescriptor? = null
    @Volatile private var running = false
    @Volatile private var serverName = ""

    /** When the tunnel came up; 0 while it is not up. The notification's speed runs only then. */
    @Volatile private var connectedSince = 0L

    private val main = Handler(Looper.getMainLooper())
    private var lastRx = -1L
    private var lastTx = -1L
    private var lastAt = 0L

    /**
     * The notification's speed: every 3 seconds, only while the tunnel is up and the screen is on.
     * The one timer Orbit keeps in the background. Main thread only.
     */
    private val speedTick = object : Runnable {
        override fun run() {
            if (connectedSince == 0L) return
            val uid = Process.myUid()
            val rx = TrafficStats.getUidRxBytes(uid)
            val tx = TrafficStats.getUidTxBytes(uid)
            val now = System.currentTimeMillis()
            if (lastRx >= 0 && rx >= 0 && tx >= 0 && now > lastAt) {
                val seconds = (now - lastAt) / 1000.0
                val down = ((rx - lastRx).coerceAtLeast(0) / seconds).toLong()
                val up = ((tx - lastTx).coerceAtLeast(0) / seconds).toLong()
                notifyConnected("↓ ${speed(down)}   ↑ ${speed(up)}")
            }
            lastRx = rx
            lastTx = tx
            lastAt = now
            main.postDelayed(this, 3000)
        }
    }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Intent.ACTION_SCREEN_ON -> startSpeed()
                Intent.ACTION_SCREEN_OFF -> main.removeCallbacks(speedTick)
            }
        }
    }

    /** qWDTT's client, while the server is a qWDTT profile; stopped from any thread. */
    @Volatile private var qwdtt: QwdttTunnel? = null

    /** naive, while the server is a NaiveProxy one; stopped from any thread. */
    @Volatile private var naive: NaiveTunnel? = null

    /** Bumped by every start request: a start a newer one replaced gives up quietly. */
    @Volatile private var generation = 0

    override fun onCreate() {
        super.onCreate()
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "VPN", NotificationManager.IMPORTANCE_LOW).apply {
                    setShowBadge(false)
                },
            )
        }
        current = this
        val screen = IntentFilter(Intent.ACTION_SCREEN_ON).apply { addAction(Intent.ACTION_SCREEN_OFF) }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(screenReceiver, screen, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(screenReceiver, screen)
        }
        // xray-core keeps every controller ever registered, so one per process, pointing at the live service
        if (!registered) {
            LibXray.registerDialerController(Protector)
            LibXray.registerListenerController(Protector)
            registered = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == VpnStore.ACTION_STOP) {
            // a qWDTT start may be waiting for VK (or the captcha) on the worker: cut it short
            stopHelpers()
            VpnStore.log(this, "отключение: кнопкой")
            worker.execute { stop(null) }
            return START_NOT_STICKY
        }
        // START, a restart by the system, or Android's always-on VPN: run the saved config
        foreground(getString(R.string.connecting))
        val mine = ++generation
        // a qWDTT start still waiting for VK would hold the worker: the new config wins
        stopHelpers()
        worker.execute { start(mine) }
        return START_STICKY
    }

    private fun start(mine: Int) {
        if (mine != generation) return
        val options = VpnStore.options(this)
        serverName = options.optString("server")
        VpnStore.publish(this, VpnStore.CONNECTING, server = serverName)
        try {
            if (running) stopCore()
            val config = JSONObject(VpnStore.configFile(this).readText())
            options.optJSONArray("notes")?.let { notes ->
                for (i in 0 until notes.length()) VpnStore.log(this, notes.optString(i))
            }
            var fallbackConfig = VpnStore.fallbackFile(this).takeIf { it.exists() }?.let { JSONObject(it.readText()) }

            // qWDTT: its client brings up the way to the server first (through VK), and the
            // server's WireGuard config becomes the proxy outbound. Before the TUN, so the phone
            // keeps its internet while VK is asked.
            options.optJSONObject("qwdtt")?.let { profile ->
                foreground(getString(R.string.connecting_vk))
                val tunnel = QwdttTunnel(this, profile)
                qwdtt = tunnel
                val settings = tunnel.start()
                tunnel.onExit = { reason ->
                    runCatching { worker.execute { if (qwdtt === tunnel) stop(reason) } }
                }
                useQwdtt(config, settings)
                fallbackConfig?.let { useQwdtt(it, settings) }
                foreground(getString(R.string.connecting))
            }

            // NaiveProxy: naive runs next to Xray and listens on the phone, the proxy outbound goes
            // there. Orbit is outside its own tunnel, so naive's sockets are too.
            options.optJSONObject("naive")?.let { server ->
                val tunnel = NaiveTunnel(this, listOf(server), "vpn")
                naive = tunnel
                val at = tunnel.start().first()
                    ?: throw IllegalStateException("NaiveProxy: не нашёлся адрес сервера ${server.optString("host")}")
                tunnel.onExit = { reason ->
                    runCatching { worker.execute { if (naive === tunnel) stop(reason) } }
                }
                useNaive(config, at)
                fallbackConfig?.let { useNaive(it, at) }
            }

            val fd = establish(options)
            val dns = options.optString("dnsIp", "1.1.1.1")
            LibXray.setDNS(Protector, "$dns:53")
            val error = runXray(config, fd)
            if (error != null) {
                // the subscription's routing did not start: Orbit's own routing, rather than no VPN
                val fallback = fallbackConfig ?: throw IllegalStateException(error)
                fallbackConfig = null
                VpnStore.log(this, "роутинг подписки не запустился ($error), включаю роутинг Orbit")
                runXray(fallback, fd)?.let { throw IllegalStateException(it) }
            }

            running = true
            val since = System.currentTimeMillis()
            VpnStore.log(this, "connected: $serverName")
            VpnStore.publish(this, VpnStore.CONNECTED, since = since, server = serverName)
            connectedSince = since
            main.post {
                notifyConnected(getString(R.string.connected))
                startSpeed()
            }
        } catch (e: Throwable) {
            if (mine != generation) {
                // replaced by a newer start, which takes it from here
                VpnStore.log(this, "start replaced: ${e.message}")
                return
            }
            VpnStore.log(this, "start failed: ${e.message}")
            stop(e.message ?: e.toString())
        }
    }

    /** Gives the qWDTT placeholder outbound (settings.orbitQwdtt, from Dart) the server's WireGuard. */
    private fun useQwdtt(config: JSONObject, settings: JSONObject) {
        val outbounds = config.optJSONArray("outbounds") ?: return
        for (i in 0 until outbounds.length()) {
            val o = outbounds.optJSONObject(i) ?: continue
            if (o.optJSONObject("settings")?.optBoolean("orbitQwdtt") == true) {
                o.put("protocol", "wireguard").put("settings", JSONObject(settings.toString()))
            }
        }
    }

    /** Points the NaiveProxy placeholder outbound (settings.orbitNaive, from Dart) at naive. */
    private fun useNaive(config: JSONObject, at: NaiveTunnel.Local) {
        val outbounds = config.optJSONArray("outbounds") ?: return
        for (i in 0 until outbounds.length()) {
            val o = outbounds.optJSONObject(i) ?: continue
            if (o.optJSONObject("settings")?.optBoolean("orbitNaive") == true) {
                val user = JSONObject().put("user", at.user).put("pass", at.pass)
                val server = JSONObject().put("address", "127.0.0.1").put("port", at.port).put("users", JSONArray().put(user))
                o.put("protocol", "socks").put("settings", JSONObject().put("servers", JSONArray().put(server)))
            }
        }
    }

    /** The programs beside Xray; from any thread, to cut short a start waiting for one. */
    private fun stopHelpers() {
        qwdtt?.stop()
        naive?.stop()
    }

    /** Starts Xray on [config] with the tunnel's [fd]; the error, or null once it runs. */
    private fun runXray(config: JSONObject, fd: Int): String? {
        // Xray appends to its log; each connection starts a fresh one
        config.optJSONObject("log")?.optString("error")?.takeIf { it.isNotEmpty() }?.let {
            runCatching { File(it).writeText("") }
        }
        val env = (config.optJSONObject("env") ?: JSONObject()).put("xray.tun.fd", fd.toString())
        // the subscription's routing may name geosite:/geoip: lists
        runCatching { env.put("xray.location.asset", GeoFiles.dir(this).path) }
            .onFailure { VpnStore.log(this, "geo files: ${it.message}") }
        config.put("env", env)
        val response = JSONObject(LibXray.invoke(request("runXray", JSONObject().put("xrayJson", config.toString()))))
        return if (response.optBoolean("success")) null else response.optString("error", "Xray не запустился")
    }

    private fun establish(options: JSONObject): Int {
        val builder = Builder()
            .setSession("Orbit")
            .setMtu(1500)
            .addAddress("172.19.0.1", 30)
            .addRoute("0.0.0.0", 0)
            .addDnsServer(options.optString("dnsIp", "1.1.1.1"))
        runCatching {
            builder.addAddress("fdfe:dcba:9876::1", 126)
            builder.addRoute("::", 0)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) builder.setMetered(false)

        val apps = options.optJSONArray("apps")
        val packages = (0 until (apps?.length() ?: 0)).map { apps!!.getString(it) }.filter { it != packageName }
        when (options.optString("appsMode")) {
            "include" -> {
                var added = 0
                for (p in packages) {
                    try {
                        builder.addAllowedApplication(p)
                        added++
                    } catch (_: PackageManager.NameNotFoundException) {
                    }
                }
                // "only these" with none of them installed would route nothing: keep Orbit out instead
                if (added == 0) builder.addDisallowedApplication(packageName)
            }
            else -> {
                // Orbit itself stays outside: its pings and subscription updates go straight to the servers
                builder.addDisallowedApplication(packageName)
                if (options.optString("appsMode") == "exclude") {
                    for (p in packages) {
                        try {
                            builder.addDisallowedApplication(p)
                        } catch (_: PackageManager.NameNotFoundException) {
                        }
                    }
                }
            }
        }

        tun?.close()
        val pfd = builder.establish() ?: throw IllegalStateException(getString(R.string.no_permission))
        tun = pfd
        return pfd.fd
    }

    private fun stopCore() {
        endSpeed()
        runCatching { LibXray.invoke(request("stopXray", JSONObject())) }
        runCatching { LibXray.resetDNS() }
        qwdtt?.let {
            qwdtt = null
            it.onExit = null
            it.stop()
        }
        naive?.let {
            naive = null
            it.onExit = null
            it.stop()
        }
        running = false
    }

    private fun stop(error: String?) {
        VpnStore.publish(this, VpnStore.DISCONNECTING, server = serverName)
        stopCore()
        runCatching { tun?.close() }
        tun = null
        VpnStore.log(this, if (error == null) "disconnected" else "stopped: $error")
        VpnStore.publish(this, VpnStore.DISCONNECTED, error = error, server = serverName)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
        stopSelf()
    }

    override fun onRevoke() {
        // another VPN took over, or the user turned Orbit off in Android's settings
        VpnStore.log(this, "отключение: VPN забрало другое приложение или его выключили в настройках Android")
        stopHelpers()
        worker.execute { stop(null) }
    }

    override fun onDestroy() {
        endSpeed()
        runCatching { unregisterReceiver(screenReceiver) }
        stopHelpers()
        if (running) {
            stopCore()
            runCatching { tun?.close() }
            VpnStore.publish(this, VpnStore.DISCONNECTED, server = serverName)
        }
        worker.shutdown()
        if (current === this) current = null
        super.onDestroy()
    }

    /** Main thread: the speed ticks again from a fresh count, if the tunnel is up and the screen on. */
    private fun startSpeed() {
        main.removeCallbacks(speedTick)
        if (connectedSince == 0L) return
        if (!getSystemService(PowerManager::class.java).isInteractive) return
        lastRx = -1
        main.post(speedTick)
    }

    /**
     * Any thread: no more speed. A tick already queued on the main thread runs before the reset
     * posted here and sees nothing to do after it, so no stale notification is left behind.
     */
    private fun endSpeed() {
        connectedSince = 0L
        main.post { main.removeCallbacks(speedTick) }
    }

    private fun speed(bytesPerSecond: Long): String {
        val kb = bytesPerSecond / 1024.0
        return if (kb < 1000) "${kb.toLong()} КБ/с" else String.format(java.util.Locale.US, "%.1f МБ/с", kb / 1024).replace('.', ',')
    }

    /** Main thread: the connected notification, with the server, the time and [text]. */
    private fun notifyConnected(text: String) {
        val since = connectedSince
        if (since == 0L) return
        val notification = notification(serverName.ifEmpty { "Orbit" }, text, since)
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION, notification)
    }

    private fun notification(title: String, text: String, since: Long = 0L): Notification {
        val open = PendingIntent.getActivity(
            this, 0,
            packageManager.getLaunchIntentForPackage(packageName),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val stop = PendingIntent.getService(
            this, 1,
            Intent(this, OrbitVpnService::class.java).setAction(VpnStore.ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL) else @Suppress("DEPRECATION") Notification.Builder(this)
        builder
            .setSmallIcon(R.drawable.ic_stat_orbit)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .addAction(Notification.Action.Builder(null, getString(R.string.disconnect), stop).build())
        if (since > 0) {
            // «Другой сервер»: Orbit opens with the server list up
            val servers = PendingIntent.getActivity(
                this, 2,
                Intent(this, MainActivity::class.java)
                    .setAction(MainActivity.ACTION_SERVERS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            builder
                .addAction(Notification.Action.Builder(null, getString(R.string.other_server), servers).build())
                .setWhen(since)
                .setShowWhen(true)
                .setUsesChronometer(true)
        }
        return builder.build()
    }

    private fun foreground(text: String) {
        val notification = notification("Orbit", text)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION, notification)
        }
    }

    /** Keeps Xray's sockets out of the tunnel. */
    private object Protector : DialerController {
        override fun protectFd(fd: Long): Boolean = current?.protect(fd.toInt()) ?: false
    }

    companion object {
        private const val CHANNEL = "orbit_vpn"
        private const val NOTIFICATION = 1

        @Volatile
        private var current: OrbitVpnService? = null
        private var registered = false

        fun request(method: String, payload: JSONObject): String =
            JSONObject().put("apiVersion", 3).put("method", method).put("payload", payload).toString()
    }
}
