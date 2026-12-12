package app.yanzhen.tianlai

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.MethodChannel
import kotlin.math.ceil
import kotlin.math.roundToInt

/** Each call requires a foreground user gesture. Raw fixes stay in this class. */
internal class OneShotLocation(private val activity: Activity) {
    private val handler = Handler(Looper.getMainLooper())
    private var ask: MethodChannel.Result? = null
    private var pending: MethodChannel.Result? = null
    private var signal: CancellationSignal? = null
    private val timeout = Runnable { finish(null, "timeout") }

    val granted get() = activity.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
        PackageManager.PERMISSION_GRANTED

    fun authorize(result: MethodChannel.Result) {
        if (granted) return result.success(true)
        if (ask != null) return result.error("busy", "正在请求位置权限", null)
        activity.requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION), 7355)
        ask = result
    }

    fun permission(code: Int): Boolean {
        if (code != 7355) return false
        ask?.success(granted)
        ask = null
        return true
    }

    fun locate(result: MethodChannel.Result) {
        if (!granted) return result.error("denied", "未获得位置权限", null)
        if (!activity.hasWindowFocus()) return result.error("inactive", "请在前台重试", null)
        if (pending != null) return result.error("busy", "正在获取位置", null)
        val manager = activity.getSystemService(LocationManager::class.java)
        val provider = LocationManager.NETWORK_PROVIDER
        val request = CancellationSignal()
        pending = result
        signal = request
        try {
            if (!manager.isProviderEnabled(provider)) return finish(null, "disabled")
            handler.postDelayed(timeout, 15000)
            LocationManagerCompat.getCurrentLocation(manager, provider, request,
                ContextCompat.getMainExecutor(activity)) { fix ->
                if (signal !== request) return@getCurrentLocation
                if (!granted || !activity.hasWindowFocus()) return@getCurrentLocation finish(null, "denied")
                if (fix == null || !fix.hasAccuracy() || !fix.accuracy.isFinite() ||
                    fix.latitude !in -90.0..90.0 || fix.longitude !in -180.0..180.0 ||
                    SystemClock.elapsedRealtimeNanos() - fix.elapsedRealtimeNanos !in 0L..120000000000L) {
                    return@getCurrentLocation finish(null, "unavailable")
                }
                finish(mapOf(
                    "lat10" to (fix.latitude * 10).roundToInt(),
                    "lon10" to (fix.longitude * 10).roundToInt(),
                    "km" to ceil(fix.accuracy / 1000.0).toInt().coerceAtLeast(1),
                    "time" to fix.time
                ), null)
            }
        } catch (_: SecurityException) {
            finish(null, "denied")
        } catch (_: RuntimeException) {
            finish(null, "unavailable")
        }
    }

    fun cancel() = finish(null, "cancelled")

    private fun finish(value: Any?, code: String?) {
        val result = pending ?: return
        pending = null
        val previous = signal
        signal = null
        handler.removeCallbacks(timeout)
        previous?.cancel()
        if (code == null) result.success(value) else result.error(code, "未获取本次位置", null)
    }

    fun close() {
        cancel()
        ask?.success(false)
        ask = null
    }
}
