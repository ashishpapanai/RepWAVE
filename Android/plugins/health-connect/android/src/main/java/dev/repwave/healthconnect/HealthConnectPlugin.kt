package dev.repwave.healthconnect

import android.content.Intent
import androidx.activity.result.ActivityResult
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import com.getcapacitor.JSArray
import androidx.health.connect.client.records.metadata.Metadata
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.ActivityCallback
import com.getcapacitor.annotation.CapacitorPlugin
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId

/**
 * Writes one strength-training session per workout to Health Connect, and reads HRV and resting
 * heart rate (if a watch or ring writes them there) for the readiness score. Each workout has a stable
 * client ID, so saving it again with a higher version updates it instead of adding a duplicate.
 */
@CapacitorPlugin(name = "HealthConnect")
class HealthConnectPlugin : Plugin() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val write = setOf(HealthPermission.getWritePermission(ExerciseSessionRecord::class))
    private val read = setOf(
        HealthPermission.getReadPermission(HeartRateVariabilityRmssdRecord::class),
        HealthPermission.getReadPermission(RestingHeartRateRecord::class),
    )
    private val contract = PermissionController.createRequestPermissionResultContract()

    private fun status(): String = when (HealthConnectClient.getSdkStatus(context)) {
        HealthConnectClient.SDK_AVAILABLE -> "available"
        HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "update"
        else -> "unavailable"
    }

    @PluginMethod
    fun availability(call: PluginCall) {
        val st = status()
        if (st != "available") { call.resolve(JSObject().put("status", st).put("granted", false)); return }
        scope.launch {
            try {
                val have = HealthConnectClient.getOrCreate(context).permissionController.getGrantedPermissions()
                call.resolve(JSObject().put("status", st).put("granted", have.containsAll(write)).put("vitals", have.any { it in read }))
            } catch (e: Exception) { call.reject(e.message ?: "Health Connect error") }
        }
    }

    @PluginMethod
    fun requestWrite(call: PluginCall) {
        if (status() != "available") { call.reject("Health Connect isn't available. Install or update it from the Play Store."); return }
        startActivityForResult(call, contract.createIntent(context, write + read), "permissionResult")
    }

    @ActivityCallback
    private fun permissionResult(call: PluginCall?, result: ActivityResult) {
        if (call == null) return
        val granted = contract.parseResult(result.resultCode, result.data)
        call.resolve(JSObject().put("granted", granted.containsAll(write)).put("vitals", granted.any { it in read }))
    }

    /** HRV (RMSSD, ms) and resting heart rate (bpm) from the last `days` days: {hrv: [{time, value}], rhr: [...]}. */
    @PluginMethod
    fun readVitals(call: PluginCall) {
        val days = (call.getInt("days") ?: 31).toLong()
        scope.launch {
            try {
                val client = HealthConnectClient.getOrCreate(context)
                val have = client.permissionController.getGrantedPermissions()
                val range = TimeRangeFilter.after(Instant.now().minusSeconds(days * 86400))
                val hrv = JSArray(); val rhr = JSArray()
                if (HealthPermission.getReadPermission(HeartRateVariabilityRmssdRecord::class) in have) {
                    client.readRecords(ReadRecordsRequest(HeartRateVariabilityRmssdRecord::class, range, pageSize = 1000)).records.forEach {
                        hrv.put(JSObject().put("time", it.time.toString()).put("value", it.heartRateVariabilityMillis))
                    }
                }
                if (HealthPermission.getReadPermission(RestingHeartRateRecord::class) in have) {
                    client.readRecords(ReadRecordsRequest(RestingHeartRateRecord::class, range, pageSize = 1000)).records.forEach {
                        rhr.put(JSObject().put("time", it.time.toString()).put("value", it.beatsPerMinute))
                    }
                }
                call.resolve(JSObject().put("hrv", hrv).put("rhr", rhr))
            } catch (e: Exception) { call.reject(e.message ?: "Couldn't read from Health Connect") }
        }
    }

    @PluginMethod
    fun saveWorkout(call: PluginCall) {
        val id = call.getString("id"); val start = call.getString("start"); val end = call.getString("end")
        if (id == null || start == null || end == null) { call.reject("id, start and end are required"); return }
        val version = (call.getInt("version") ?: 1).toLong()
        scope.launch {
            try {
                val s = Instant.parse(start); val e = Instant.parse(end)
                val rules = ZoneId.systemDefault().rules
                val record = ExerciseSessionRecord(
                    startTime = s, startZoneOffset = rules.getOffset(s),
                    endTime = e, endZoneOffset = rules.getOffset(e),
                    metadata = Metadata.manualEntry(clientRecordId = id, clientRecordVersion = version),
                    exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING,
                    title = call.getString("title"), notes = call.getString("notes"),
                )
                HealthConnectClient.getOrCreate(context).insertRecords(listOf(record))
                call.resolve()
            } catch (ex: Exception) { call.reject(ex.message ?: "Couldn't save to Health Connect") }
        }
    }

    @PluginMethod
    fun openSettings(call: PluginCall) {
        try {
            context.startActivity(Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            call.resolve()
        } catch (e: Exception) { call.reject("Couldn't open Health Connect") }
    }
}
