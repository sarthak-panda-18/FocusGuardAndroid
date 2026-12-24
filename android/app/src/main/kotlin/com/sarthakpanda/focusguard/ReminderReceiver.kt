package com.sarthakpanda.focusguard

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class ReminderReceiver : BroadcastReceiver() {
    companion object {
        const val EXTRA_REMINDER_ID = "reminder_id"
        const val EXTRA_IS_PRE_ALERT = "is_pre_alert"
        const val CHANNEL_REMINDERS = "focusguard_reminders"
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val id = intent?.getLongExtra(EXTRA_REMINDER_ID, -1L) ?: -1L
        val isPre = intent?.getBooleanExtra(EXTRA_IS_PRE_ALERT, false) ?: false
        if (id <= 0L) {
            BlocklistStore.evaluateDueReminders(context)
            return
        }

        val item = BlocklistStore.getReminderById(context, id) ?: return
        if (item.completed) return

        val alreadySent = if (isPre) item.preAlertSent else item.dueAlertSent
        if (alreadySent) return

        BlocklistStore.markReminderAlertSent(context, id, isPre)
        showReminderNotification(context, item.id, item.title, item.eventAtMs, item.preAlertMinutes, isPre)
        // Automatically reschedule repeating reminders (e.g. daily at 7:00 PM)
        if (!isPre && item.repeatDaysMask != 0) {
            BlocklistStore.advanceRepeatingReminder(context, item)
        }
    }

    private fun showReminderNotification(
        context: Context,
        id: Long,
        title: String,
        eventAtMs: Long,
        preAlertMinutes: Int,
        isPre: Boolean
    ) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                CHANNEL_REMINDERS,
                "Scheduled Event Reminders",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Pre-alerts (e.g. 5 minutes before) and exact-time alerts for scheduled tasks."
                enableVibration(true)
            }
            nm.createNotificationChannel(ch)
        }

        val timeFmt = SimpleDateFormat("h:mm a", Locale.getDefault()).format(Date(eventAtMs))
        val notifTitle = if (isPre) {
            val m = preAlertMinutes.coerceAtLeast(1)
            if (m == 1) "In 1 min: $title" else "In ${m}m: $title"
        } else {
            "Starting now: $title"
        }
        val notifBody = if (isPre) {
            "Scheduled for $timeFmt — wrap up and get ready to focus."
        } else {
            "It's $timeFmt — time for your scheduled focus task."
        }

        val openPi = PendingIntent.getActivity(
            context,
            (id.toInt() * 10) + (if (isPre) 1 else 2),
            Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra("open_tab", 1)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val n = NotificationCompat.Builder(context, CHANNEL_REMINDERS)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(notifTitle)
            .setContentText(notifBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(notifBody))
            .setContentIntent(openPi)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .build()

        val notifId = 5000 + ((id % 1000).toInt() * 2) + (if (isPre) 0 else 1)
        nm.notify(notifId, n)
    }
}
