package dev.abdullah.dose_wise

import android.content.Intent
import android.os.Bundle
import dev.abdullah.dose_wise.reminders.DoseActions
import dev.abdullah.dose_wise.reminders.ReminderChannel
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

// FragmentActivity is required by local_auth's biometric prompt.
class MainActivity : FlutterFragmentActivity() {
    private var reminders: ReminderChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // A recreated or relaunched-from-recents activity sees its old intent
        // again; the tap it carries has been recorded already.
        val replayed = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!replayed) DoseActions.record(applicationContext, intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        DoseActions.record(applicationContext, intent)
        super.onNewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        reminders = ReminderChannel(this, flutterEngine.dartExecutor.binaryMessenger).also { it.attach() }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        reminders?.detach()
        reminders = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
