package app.yanzhen.tianlai

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import kotlin.math.round
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Health Connect 读取桥。
 *
 * 只读：步数、体重、血压。所有失败都退回给 Dart，由生活页降级为手动录入；
 * 这里不写任何数据，也不在没授权时假装有数据。
 *
 * 权限模型（Android 14+ / API 34+ 为系统模块；API 26–33 需要用户安装 Health Connect 应用）：
 * 读权限在 Manifest 里声明，用户通过 Health Connect 的授权页授予，
 * 授权状态用 `PermissionController.getGrantedPermissions()` 查询。
 */
class HealthBridge(private val activity: Activity) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var permissionResult: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private var pendingRationale = false

    // 健康读权限在 Android 14+ 走平台的运行时权限流程。别用
    // PermissionController.createRequestPermissionResultContract()：它发的
    // androidx.activity.result.contract.action.REQUEST_PERMISSIONS 在本机
    // （HyperOS）没有任何 Activity 处理，startActivityForResult 直接抛
    // ActivityNotFoundException。平台动作 android.content.pm.action.REQUEST_PERMISSIONS
    // 才有系统实现。
    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_PERMISSION) return false
        val granted =
            permissions.indices
                .filter { grantResults.getOrNull(it) == PackageManager.PERMISSION_GRANTED }
                .map { permissions[it] }
                .toSet()
        onPermissionsResult(granted)
        return true
    }

    // Android 13 及以下 Health Connect 是独立应用，授权页由它自己提供，
    // 仍用 androidx 契约把请求转给 com.google.android.apps.healthdata。
    private val appPermissionContract =
        PermissionController.createRequestPermissionResultContract()

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_HEALTH_CONNECT) return false
        val granted =
            try {
                appPermissionContract.parseResult(resultCode, data)
            } catch (_: Exception) {
                emptySet()
            }
        onPermissionsResult(granted)
        return true
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "grantedKinds" -> {
                val client = client() ?: return result.success(null)
                scope.launch {
                    try {
                        result.success(client.permissionController.getGrantedPermissions().mapNotNull { kindFor(it) })
                    } catch (failure: Exception) {
                        result.error("status_failed", "暂时无法检查健康权限", null)
                    }
                }
            }
            "readDay" -> readDay(call, result)
            "requestPermissions" -> requestPermissions(result)
            "openSettings" -> openSettings(result)
            "hasRationaleRequest" -> {
                // 冷启动时由 Dart 取走一次；取走即清除，避免重复打开。
                val pending = pendingRationale
                pendingRationale = false
                result.success(pending)
            }
            else -> result.notImplemented()
        }
    }

    /** 由 MainActivity 在创建/复用实例时把通道交给桥，用于主动推送权限说明请求。 */
    fun attach(methodChannel: MethodChannel) {
        channel = methodChannel
    }

    /**
     * Health Connect 会用 ACTION_SHOW_PERMISSIONS_RATIONALE 打开本应用。
     *
     * 冷启动时 Flutter 还没注册好通道，先记下来等 Dart 来取；
     * 运行中（onNewIntent）直接推送。
     */
    fun onRationaleIntent(intent: Intent?, deliverNow: Boolean) {
        if (intent?.action != RATIONALE_ACTION) return
        if (deliverNow) {
            val current = channel
            if (current != null) {
                current.invokeMethod("rationaleRequested", null)
                return
            }
        }
        pendingRationale = true
    }

    /** 打开系统里管理 Health Connect 授权的页面；找不到就退到应用详情页。 */
    private fun openSettings(result: MethodChannel.Result) {
        val candidates =
            listOf(
                Intent(HEALTH_CONNECT_SETTINGS_ACTION)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$HEALTH_CONNECT_PACKAGE"),
                )
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        for (intent in candidates) {
            try {
                if (intent.resolveActivity(activity.packageManager) != null) {
                    activity.startActivity(intent)
                    result.success(true)
                    return
                }
            } catch (failure: Exception) {
                // 试下一个入口
            }
        }
        result.error("settings", "没有可打开的健康数据设置页", null)
    }

    private fun availability(): String =
        try {
            when (HealthConnectClient.getSdkStatus(activity)) {
                HealthConnectClient.SDK_AVAILABLE -> "available"
                // 1.1.0 在 API 28–33 只检查 HC 应用是否安装，没装就返回
                // «需要更新»；那几代系统没有可更新的系统模块，实际是未安装。
                HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED ->
                    if (Build.VERSION.SDK_INT >= 34) "updateRequired" else "notInstalled"
                else -> if (Build.VERSION.SDK_INT >= 28) "notInstalled" else "unsupported"
            }
        } catch (_: Exception) {
            if (Build.VERSION.SDK_INT >= 28) "notInstalled" else "unsupported"
        }

    private fun client(): HealthConnectClient? =
        try {
            if (availability() == "available") HealthConnectClient.getOrCreate(activity) else null
        } catch (_: Exception) {
            null
        }

    private fun requestPermissions(result: MethodChannel.Result) {
        if (client() == null) {
            result.success(emptyList<String>())
            return
        }
        if (permissionResult != null) {
            result.error("busy", "上一次授权请求还没结束", null)
            return
        }
        permissionResult = result
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                activity.requestPermissions(READ_PERMISSIONS.toTypedArray(), REQUEST_PERMISSION)
            } else {
                activity.startActivityForResult(
                    appPermissionContract.createIntent(activity, READ_PERMISSIONS),
                    REQUEST_HEALTH_CONNECT,
                )
            }
        } catch (failure: Exception) {
            permissionResult = null
            Log.e("HealthBridge", "打开健康授权页失败", failure)
            result.error(
                "permission_failed",
                "${failure.javaClass.simpleName}: ${failure.message}",
                null,
            )
        }
    }

    private fun onPermissionsResult(granted: Set<String>) {
        val callback = permissionResult ?: return
        permissionResult = null
        callback.success(granted.mapNotNull { kindFor(it) })
    }

    private fun readDay(call: MethodCall, result: MethodChannel.Result) {
        val startMillis = call.argument<Number>("startMillis")?.toLong()
        val endMillis = call.argument<Number>("endMillis")?.toLong()
        if (startMillis == null || endMillis == null || endMillis <= startMillis) {
            result.error("arguments", "缺少读取时间范围", null)
            return
        }
        val client = client()
        if (client == null) {
            // 没安装或系统不支持：让 Dart 按「未接入」处理，不报错。
            result.success(mapOf("state" to availability()))
            return
        }
        scope.launch {
            try {
                val granted =
                    client.permissionController
                        .getGrantedPermissions()
                        .mapNotNull { kindFor(it) }
                        .sorted()
                val range =
                    TimeRangeFilter.between(
                        Instant.ofEpochMilli(startMillis),
                        Instant.ofEpochMilli(endMillis),
                    )
                result.success(
                    mapOf(
                        "state" to "available",
                        "granted" to granted,
                        "steps" to if ("steps" in granted) readSteps(client, range) else null,
                        "weight" to if ("weight" in granted) readWeight(client, range) else null,
                        "bloodPressure" to
                            if ("bloodPressure" in granted) readBloodPressure(client, range) else null,
                    ),
                )
            } catch (failure: SecurityException) {
                result.error("read_failed", "没有读取健康数据的权限", null)
            } catch (failure: Exception) {
                result.error("read_failed", failure.message ?: "读取健康数据失败", null)
            }
        }
    }

    /** 当天所有步数记录求和；昨天与前天的记录不会被算进来。 */
    private suspend fun readSteps(
        client: HealthConnectClient,
        range: TimeRangeFilter,
    ): Map<String, Any>? {
        val records =
            client
                .readRecords(
                    ReadRecordsRequest(
                        recordType = StepsRecord::class,
                        timeRangeFilter = range,
                        ascendingOrder = true,
                    ),
                )
                .records
        if (records.isEmpty()) return null
        val total = records.sumOf { it.count }
        val recordedAt = records.maxOf { it.endTime.toEpochMilli() }
        return mapOf("count" to total, "recordedAt" to recordedAt)
    }

    private suspend fun readWeight(
        client: HealthConnectClient,
        range: TimeRangeFilter,
    ): Map<String, Any>? {
        val records =
            client
                .readRecords(
                    ReadRecordsRequest(
                        recordType = WeightRecord::class,
                        timeRangeFilter = range,
                        ascendingOrder = true,
                    ),
                )
                .records
        val record = records.maxByOrNull { it.time } ?: return null
        val kilograms = round(record.weight.inKilograms * 10.0) / 10.0
        return mapOf("kilograms" to kilograms, "recordedAt" to record.time.toEpochMilli())
    }

    private suspend fun readBloodPressure(
        client: HealthConnectClient,
        range: TimeRangeFilter,
    ): Map<String, Any>? {
        val records =
            client
                .readRecords(
                    ReadRecordsRequest(
                        recordType = BloodPressureRecord::class,
                        timeRangeFilter = range,
                        ascendingOrder = true,
                    ),
                )
                .records
        val record = records.maxByOrNull { it.time } ?: return null
        return mapOf(
            "systolic" to round(record.systolic.inMillimetersOfMercury).toInt(),
            "diastolic" to round(record.diastolic.inMillimetersOfMercury).toInt(),
            "recordedAt" to record.time.toEpochMilli(),
        )
    }

    companion object {
        private const val RATIONALE_ACTION = "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"
        // 请求码全应用唯一（见 BackupBridge 注释）；本 bridge 使用 72x 段。
        private const val REQUEST_PERMISSION = 720
        private const val REQUEST_HEALTH_CONNECT = 721
        private const val HEALTH_CONNECT_SETTINGS_ACTION =
            "androidx.health.ACTION_HEALTH_CONNECT_SETTINGS"
        private const val HEALTH_CONNECT_PACKAGE = "com.google.android.apps.healthdata"
        private val STEPS_READ = HealthPermission.getReadPermission(StepsRecord::class)
        private val WEIGHT_READ = HealthPermission.getReadPermission(WeightRecord::class)
        private val PRESSURE_READ = HealthPermission.getReadPermission(BloodPressureRecord::class)
        private val READ_PERMISSIONS = setOf(STEPS_READ, WEIGHT_READ, PRESSURE_READ)

        private fun kindFor(permission: String): String? =
            when (permission) {
                STEPS_READ -> "steps"
                WEIGHT_READ -> "weight"
                PRESSURE_READ -> "bloodPressure"
                else -> null
            }
    }
}
