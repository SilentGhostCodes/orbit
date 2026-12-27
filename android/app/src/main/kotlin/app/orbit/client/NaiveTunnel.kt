package app.orbit.client

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URLEncoder
import java.security.SecureRandom

/**
 * NaiveProxy (github.com/klzgrad/naiveproxy): an HTTPS or QUIC proxy whose client is Chrome's
 * network code. The client is a separate program, `libnaive.so` (the project's own release, put in
 * the APK by CI). It listens on 127.0.0.1 as a SOCKS server, one port per server in [servers]
 * (NaiveServer.toJson in Dart), and Xray's socks outbound goes there: phone → Xray → naive → server.
 *
 * The ports ask for a password made up at every start: other apps on the phone could find them.
 * [name] keeps the config files of naives running at the same time apart. [quiet]: no log lines
 * (pings).
 */
class NaiveTunnel(
    private val ctx: Context,
    private val servers: List<JSONObject>,
    private val name: String,
    private val quiet: Boolean = false,
) {
    data class Local(val port: Int, val user: String, val pass: String)

    private val lock = Any()
    private val processes = mutableListOf<Process>()

    @Volatile private var cancelled = false
    @Volatile private var lastError: String? = null

    /** naive's ERR_ codes already logged: it repeats them for every connection. */
    private val seen = mutableSetOf<String>()

    /** Called (on the reader thread) when naive exits by itself after [start] returned. */
    @Volatile var onExit: ((String) -> Unit)? = null

    private val dir = File(ctx.filesDir, "naive")

    /** Blocks until naive listens; where, for each server, or null for one whose name does not resolve. */
    fun start(): List<Local?> {
        val binary = File(ctx.applicationInfo.nativeLibraryDir, "libnaive.so")
        if (!binary.exists()) throw IllegalStateException("В этой сборке нет клиента NaiveProxy")
        dir.mkdirs()

        val ready = arrayOfNulls<Local>(servers.size)
        val usable = servers.indices.mapNotNull { i -> address(servers[i])?.let { i to it } }
        // headers and concurrency are set for a whole naive, so servers that differ get their own
        val groups = usable.groupBy { (i, _) -> servers[i].optString("extraHeaders") to servers[i].optInt("concurrency", 1) }
        val started = groups.entries.withIndex().map { (n, group) ->
            val (headers, concurrency) = group.key
            val listen = JSONArray()
            val proxy = JSONArray()
            val rules = linkedSetOf<String>()
            for ((i, ip) in group.value) {
                val s = servers[i]
                val at = Local(freePort(), token(), token())
                ready[i] = at
                listen.put("socks://${at.user}:${at.pass}@127.0.0.1:${at.port}")
                proxy.put(uri(s))
                // naive's own resolver may not work outside an Android app: it is told the address
                if (ip.isNotEmpty()) rules += "MAP ${asked(s)} $ip"
            }
            val config = JSONObject().put("listen", listen).put("proxy", proxy).put("log", "")
            if (rules.isNotEmpty()) config.put("host-resolver-rules", rules.joinToString(","))
            if (headers.isNotEmpty()) config.put("extra-headers", headers)
            if (concurrency > 1) config.put("insecure-concurrency", concurrency)
            launch(binary, File(dir, "$name-$n.json"), config)
        }
        if (!quiet) {
            for (s in servers) {
                VpnStore.log(ctx, "NaiveProxy: запуск, сервер ${s.optString("host")}:${s.optInt("port", 443)}" + if (s.optBoolean("quic")) ", QUIC" else "")
            }
        }
        val deadline = System.currentTimeMillis() + START_TIMEOUT_MS
        for (at in ready.filterNotNull()) {
            while (!listening(at.port)) {
                if (cancelled) throw IllegalStateException("Подключение отменено")
                if (started.any { it.ended() } || System.currentTimeMillis() > deadline) {
                    stop()
                    throw IllegalStateException("NaiveProxy не запустился" + (lastError?.let { ": $it" } ?: ""))
                }
                Thread.sleep(40)
            }
        }
        return ready.toList()
    }

    fun stop() {
        cancelled = true
        synchronized(lock) { processes.toList() }.forEach { runCatching { it.destroy() } }
    }

    private fun launch(binary: File, file: File, config: JSONObject): Process {
        // the password is in the file, not on the command line, and the file goes once it is read
        file.writeText(config.toString())
        val process = synchronized(lock) {
            if (cancelled) throw IllegalStateException("Подключение отменено")
            ProcessBuilder(binary.path, file.path).directory(dir).redirectErrorStream(true).start().also { processes += it }
        }
        Thread({ read(process, file) }, "naive-reader").apply { isDaemon = true }.start()
        return process
    }

    /**
     * naive's log names every site it connects to, so only error codes leave it: «ERR_…», each once.
     * The output has to be read to the end anyway, or naive would block on a full pipe.
     */
    private fun read(process: Process, file: File) {
        runCatching {
            process.inputStream.bufferedReader(Charsets.UTF_8).useLines { lines ->
                for (line in lines) {
                    if (line.contains("Listening on")) file.delete()
                    val code = ERROR.find(line)?.value?.takeIf { it !in USUAL }
                    if (code != null) {
                        lastError = code
                        if (!quiet && seen.size < 20 && seen.add(code)) VpnStore.log(ctx, "NaiveProxy: ошибка $code")
                    } else if (line.startsWith("Invalid") || line.startsWith("Error reading")) {
                        lastError = line.take(80)
                    }
                }
            }
        }
        file.delete()
        val code = runCatching { process.waitFor() }.getOrDefault(-1)
        if (!cancelled) {
            val reason = "NaiveProxy завершился (код $code)" + (lastError?.let { ": $it" } ?: "")
            onExit?.invoke(reason)
        }
    }

    /** The name naive asks for: the server's, or the one its link gives. */
    private fun asked(s: JSONObject) = s.optString("sni").ifEmpty { s.optString("host") }

    /** The IP to reach [s] at; empty when its host is one already and needs no rule; null if not found. */
    private fun address(s: JSONObject): String? {
        val host = s.optString("host")
        val literal = host.contains(':') || IPV4.matches(host)
        if (literal) return if (asked(s) == host) "" else bracketed(host)
        val all = runCatching { InetAddress.getAllByName(host).toList() }.getOrNull() ?: return null
        val ip = all.firstOrNull { it is Inet4Address } ?: all.firstOrNull() ?: return null
        return bracketed(ip.hostAddress?.substringBefore('%') ?: return null)
    }

    private fun uri(s: JSONObject): String {
        val identity = "${encode(s.optString("user"))}:${encode(s.optString("password"))}@".takeIf { it != ":@" } ?: ""
        return "${if (s.optBoolean("quic")) "quic" else "https"}://$identity${bracketed(asked(s))}:${s.optInt("port", 443)}"
    }

    private fun bracketed(host: String) = if (host.contains(':')) "[$host]" else host

    /** For a URI's user and password: everything but letters and digits as %XX. */
    private fun encode(text: String) = URLEncoder.encode(text, "UTF-8").replace("+", "%20").replace("*", "%2A")

    private fun freePort(): Int = ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { it.localPort }

    private fun token(): String = ByteArray(12).also { random.nextBytes(it) }.joinToString("") { "%02x".format(it) }

    private fun listening(port: Int): Boolean =
        runCatching { Socket().use { it.connect(InetSocketAddress("127.0.0.1", port), 200) } }.isSuccess

    /** Process.isAlive needs Android 8. */
    private fun Process.ended(): Boolean = runCatching { exitValue() }.isSuccess

    private companion object {
        const val START_TIMEOUT_MS = 10_000L
        val ERROR = Regex("ERR_[A-Z0-9_]+")

        /** How connections end when nothing is wrong. */
        val USUAL = setOf("ERR_CONNECTION_CLOSED", "ERR_ABORTED", "ERR_TIMED_OUT", "ERR_IO_PENDING", "ERR_CONNECTION_RESET")
        val IPV4 = Regex("""\d{1,3}(\.\d{1,3}){3}""")
        val random = SecureRandom()
    }
}
