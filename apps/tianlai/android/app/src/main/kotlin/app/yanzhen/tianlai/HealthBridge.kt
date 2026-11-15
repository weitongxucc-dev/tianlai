package app.yanzhen.tianlai

import android.app.Activity
import androidx.activity.ComponentActivity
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

    private val permissionLauncher =
        (activity as ComponentActivity).registerForActivityResult(
            PermissionController.createRequestPermissionResultContract(),
        ) { granted -> onPermissionsResult(granted) }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "readDay" -> readDay(call, result)
            "requestPermissions" -> requestPermissions(result)
            else -> result.notImplemented()
        }
    }

    private fun availability(): String =
        when (HealthConnectClient.getSdkStatus(activity)) {
            HealthConnectClient.SDK_AVAILABLE -> "available"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "updateRequired"
            else -> "notInstalled"
        }

    private fun client(): HealthConnectClient? =
        if (availability() == "available") HealthConnectClient.getOrCreate(activity) else null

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
            permissionLauncher.launch(READ_PERMISSIONS)
        } catch (failure: Exception) {
            permissionResult = null
            result.error("permission_failed", failure.message ?: "无法打开授权页", null)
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
