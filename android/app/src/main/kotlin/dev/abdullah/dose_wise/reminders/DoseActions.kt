package dev.abdullah.dose_wise.reminders

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import dev.abdullah.dose_wise.MainActivity

/** The Take and Skip buttons on a reminder. */
object DoseActions {
    const val TAKE = "take"
    const val SKIP = "skip"

    private const val ACTION = "dev.abdullah.dose_wise.DOSE_ACTION"
    private const val OUTCOME = "outcome"

    fun pendingIntent(context: Context, doseKey: String, outcome: String): PendingIntent {
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        // Extras do not tell two PendingIntents apart; the data URI does.
        val intent = Intent(ACTION)
            .setData(Uri.Builder().scheme("dose").authority(outcome).appendPath(doseKey).build())
            .putExtra(OUTCOME, outcome)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.getBroadcast(context, 0, intent.setClass(context, DoseActionReceiver::class.java), flags)
        } else {
            // Before Android 12 a broadcast button works on a locked phone, for
            // anyone. Opening the app makes the system ask for the unlock.
            PendingIntent.getActivity(context, 0, intent.setClass(context, MainActivity::class.java), flags)
        }
    }

    /** Records the tap [intent] carries. False when it is not a Take or Skip. */
    fun record(context: Context, intent: Intent): Boolean {
        if (intent.action != ACTION) return false
        val doseKey = checkNotNull(intent.data?.lastPathSegment) { "A dose button without its dose" }
        val outcome = checkNotNull(intent.getStringExtra(OUTCOME)) { "A dose button without its outcome" }
        ReminderEngine(context).act(doseKey, outcome)
        return true
    }
}

class DoseActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        DoseActions.record(context, intent)
    }
}

/**
 * Brings the app forward the way its launcher icon does. The activity is named
 * here because looking it up finds nothing before the phone's first unlock.
 */
internal fun openAppIntent(context: Context): Intent =
    Intent(context, MainActivity::class.java)
        .setAction(Intent.ACTION_MAIN)
        .addCategory(Intent.CATEGORY_LAUNCHER)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
