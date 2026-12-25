package dev.abdullah.dose_wise.reminders

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.time.Instant

/** The Dart side's way to the reminder engine. */
class ReminderChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val engine = ReminderEngine(activity.applicationContext)

    // Keystore and file work stays off the UI thread.
    private val channel = MethodChannel(
        messenger,
        "dose_wise/reminders",
        StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue(),
    )

    private val recorded = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = channel.invokeMethod("actionsRecorded", null)
    }

    fun attach() {
        channel.setMethodCallHandler(::handle)
        ContextCompat.registerReceiver(
            activity,
            recorded,
            IntentFilter(ReminderEngine.ACTION_RECORDED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    fun detach() {
        channel.setMethodCallHandler(null)
        activity.unregisterReceiver(recorded)
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "replacePlan" -> {
                engine.replacePlan(call.required("timing"), call.required("names"))
                result.success(null)
            }
            "clear" -> {
                engine.clear()
                result.success(null)
            }
            "pendingActions" -> result.success(
                engine.pendingActions().map {
                    mapOf("dose" to it.doseKey, "outcome" to it.outcome, "at" to it.at.toEpochMilli())
                },
            )
            "acknowledge" -> {
                engine.acknowledge(
                    call.required<List<Map<String, Any>>>("actions").map {
                        DoseAction(
                            it.getValue("dose") as String,
                            it.getValue("outcome") as String,
                            Instant.ofEpochMilli((it.getValue("at") as Number).toLong()),
                        )
                    },
                )
                result.success(null)
            }
            "health" -> result.success(
                mapOf(
                    "notifications" to DoseNotifier(activity).isAllowed,
                    "exactAlarms" to DoseAlarm(activity).isExact,
                    "keptWhenUnused" to keptWhenUnused(),
                ),
            )
            "openSettings" -> {
                activity.startActivity(settings(call.required("page")))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Whether Android leaves the app alone when it is not opened for months. */
    private fun keptWhenUnused(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.R || activity.packageManager.isAutoRevokeWhitelisted

    private fun settings(page: String): Intent {
        val app = Uri.fromParts("package", activity.packageName, null)
        return when (page) {
            "notifications" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            } else {
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app)
            }
            "exactAlarms" -> {
                check(Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) { "Exact alarms need no permission here" }
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, app)
            }
            "app" -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app)
            else -> throw IllegalArgumentException("Unknown settings page $page")
        }
    }

    private inline fun <reified T : Any> MethodCall.required(name: String): T =
        requireNotNull(argument<T>(name)) { "$method needs $name" }
}
