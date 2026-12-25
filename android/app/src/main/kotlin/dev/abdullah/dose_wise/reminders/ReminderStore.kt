package dev.abdullah.dose_wise.reminders

import android.content.Context
import android.os.UserManager
import java.io.File
import java.time.Instant
import org.json.JSONArray
import org.json.JSONObject

/** A Take or Skip tapped on a notification, waiting to be written into the vault. */
data class DoseAction(val doseKey: String, val outcome: String, val at: Instant)

/** The words on a reminder. */
data class ReminderText(val title: String, val body: String)

/**
 * What the reminder chain needs while the app is closed.
 *
 * Times, the watermark and tapped actions sit in device-protected storage, so
 * reminders work after a restart that nobody has unlocked yet. They name a
 * medication only by its random id. The names sit in credential-protected
 * storage, which stays shut until the first unlock.
 */
class ReminderStore(context: Context) {
    private val unlocked = context.getSystemService(UserManager::class.java).isUserUnlocked
    private val early = context.createDeviceProtectedStorageContext().noBackupFilesDir
    private val timing = SealedFile(File(early, "reminder_times"))
    private val mark = SealedFile(File(early, "reminder_mark"))
    private val actions = SealedFile(File(early, "reminder_actions"))
    private val names = if (unlocked) SealedFile(File(context.noBackupFilesDir, "reminder_names")) else null

    fun readTiming(): Sealed = timing.read()

    fun readMark(): Watermark? = when (val stored = mark.read()) {
        is Sealed.Content -> Watermark.parse(stored.text)
        Sealed.Absent, Sealed.Unreadable -> null
    }

    fun writeMark(value: Watermark) = mark.write(value.toString())

    fun writePlan(timing: String, names: String) {
        checkNotNull(this.names) { "The app runs only after the phone is unlocked" }.write(names)
        this.timing.write(timing)
    }

    /** The reminder's words by medication id; null while the names are out of reach. */
    fun readNames(): Map<String, ReminderText>? = when (val stored = names?.read()) {
        is Sealed.Content -> JSONObject(stored.text).let { json ->
            json.keys().asSequence().associateWith { id ->
                json.getJSONObject(id).let { ReminderText(it.getString("title"), it.getString("body")) }
            }
        }
        null, Sealed.Absent, Sealed.Unreadable -> null
    }

    fun readActions(): List<DoseAction> = when (val stored = actions.read()) {
        is Sealed.Content -> JSONArray(stored.text).let { json ->
            List(json.length()) { i ->
                json.getJSONObject(i).let {
                    DoseAction(it.getString("dose"), it.getString("outcome"), Instant.ofEpochMilli(it.getLong("at")))
                }
            }
        }
        Sealed.Absent, Sealed.Unreadable -> emptyList()
    }

    fun writeActions(value: List<DoseAction>) = actions.write(
        JSONArray(
            value.map {
                JSONObject()
                    .put("dose", it.doseKey)
                    .put("outcome", it.outcome)
                    .put("at", it.at.toEpochMilli())
            },
        ).toString(),
    )

    /** Forgets the plan. Tapped actions stay: they are doses the person recorded. */
    fun clearPlan() {
        timing.delete()
        mark.delete()
        checkNotNull(names) { "The app runs only after the phone is unlocked" }.delete()
    }
}
