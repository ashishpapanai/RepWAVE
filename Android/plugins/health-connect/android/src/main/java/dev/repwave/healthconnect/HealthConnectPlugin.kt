package dev.repwave.healthconnect

import android.content.Intent
import androidx.activity.result.ActivityResult
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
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
 * Writes one strength-training session per workout to Health Connect. Each workout has a stable
 * client ID, so saving it again with a higher version updates it instead of adding a duplicate.
 */
@CapacitorPlugin(name = "HealthConnect")
class HealthConnectPlugin : Plugin() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val write = setOf(HealthPermission.getWritePermission(ExerciseSessionRecord::class))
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
                val granted = HealthConnectClient.getOrCreate(context).permissionController.getGrantedPermissions().containsAll(write)
                call.resolve(JSObject().put("status", st).put("granted", granted))
            } catch (e: Exception) { call.reject(e.message ?: "Health Connect error") }
        }
    }

    @PluginMethod
    fun requestWrite(call: PluginCall) {
        if (status() != "available") { call.reject("Health Connect isn't available. Install or update it from the Play Store."); return }
        startActivityForResult(call, contract.createIntent(context, write), "permissionResult")
    }

    @ActivityCallback
    private fun permissionResult(call: PluginCall?, result: ActivityResult) {
        if (call == null) return
        val granted = contract.parseResult(result.resultCode, result.data)
        call.resolve(JSObject().put("granted", granted.containsAll(write)))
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
