package app.orbit.client

import android.annotation.TargetApi
import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/**
 * What ended Orbit, for its log page (crash.log, next to the other logs; Dart adds its own errors).
 * An uncaught exception of the app's process is written as it happens; everything else (a crash of
 * the core or of Flutter, no answer, no memory) is told by Android at the next launch, Android 11+.
 * Nothing leaves the phone unless the user shares the logs.
 */
object CrashLog {
    private const val LIMIT = 64 * 1024L
    private var installed = false

    private fun file(ctx: Context) = File(ctx.filesDir, "crash.log")

    /** The time of the newest exit already written. */
    private fun mark(ctx: Context) = File(ctx.filesDir, "crash.seen")

    /** Called when the activity starts; once per process. */
    fun install(context: Context) {
        if (installed) return
        installed = true
        val ctx = context.applicationContext
        val next = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            runCatching { write(ctx, System.currentTimeMillis(), "Ошибка приложения (${t.name}): ${e.stackTraceToString()}") }
            next?.uncaughtException(t, e)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            thread(name = "exits", isDaemon = true) { runCatching { exits(ctx) } }
        }
    }

    @TargetApi(Build.VERSION_CODES.R)
    private fun exits(ctx: Context) {
        val seen = runCatching { mark(ctx).readText().trim().toLong() }.getOrDefault(0L)
        val all = ctx.getSystemService(ActivityManager::class.java)
            .getHistoricalProcessExitReasons(ctx.packageName, 0, 16)
        val newest = all.maxOfOrNull { it.timestamp } ?: return
        for (info in all.filter { it.timestamp > seen }.sortedBy { it.timestamp }) {
            val reason = when (info.reason) {
                ApplicationExitInfo.REASON_CRASH -> "ошибка в коде"
                ApplicationExitInfo.REASON_CRASH_NATIVE -> "ошибка в ядре или движке"
                ApplicationExitInfo.REASON_ANR -> "приложение не отвечало"
                ApplicationExitInfo.REASON_LOW_MEMORY -> "не хватило памяти"
                ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "слишком большой расход ресурсов"
                ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "ошибка при запуске"
                ApplicationExitInfo.REASON_SIGNALED -> "сигнал ${info.status}"
                // closed by the user or by an update: nothing went wrong
                else -> null
            } ?: continue
            val process = if (info.processName.endsWith(":vpn")) "VPN" else "приложения"
            val details = info.description?.let { ": $it" } ?: ""
            // killed in the background is Android's business as usual, not Orbit's error
            val usual = info.reason == ApplicationExitInfo.REASON_SIGNALED ||
                info.reason == ApplicationExitInfo.REASON_LOW_MEMORY
            write(
                ctx,
                info.timestamp,
                "${if (usual) "Система: процесс" else "Ошибка: процесс"} $process закрыт — $reason$details, память ${info.pss / 1024} МБ\n${trace(info)}",
            )
        }
        mark(ctx).writeText(newest.toString())
    }

    /** Where the main thread stood when the app stopped answering; other reasons bring no text. */
    @TargetApi(Build.VERSION_CODES.R)
    private fun trace(info: ApplicationExitInfo): String {
        if (info.reason != ApplicationExitInfo.REASON_ANR) return ""
        return runCatching {
            info.traceInputStream?.bufferedReader()?.useLines { lines ->
                lines.dropWhile { !it.startsWith("\"main\"") }.takeWhile { it.isNotBlank() }.take(40).joinToString("\n")
            }
        }.getOrNull() ?: ""
    }

    @Synchronized
    private fun write(ctx: Context, at: Long, text: String) {
        val f = file(ctx)
        if (f.length() > LIMIT) f.delete()
        val time = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date(at))
        val lines = text.trimEnd().lines().take(60)
        f.appendText("$time ${lines.first()}\n" + lines.drop(1).joinToString("") { "  ${it.trim()}\n" })
    }
}
