package com.sarthakpanda.focusguard

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class BootAndUnlockReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_USER_PRESENT -> {
                BlocklistStore.incrementUnlock(context)
            }
            Intent.ACTION_BOOT_COMPLETED -> {
                BlocklistStore.rescheduleAllReminders(context)
                val p = BlocklistStore.prefs(context)
                if (p.getBoolean("is_active", false) && p.getLong("end_time_ms", 0L) > System.currentTimeMillis()) {
                    val ti = Intent(context, FocusTimerService::class.java).apply { action = FocusTimerService.ACTION_START }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(ti) else context.startService(ti)
                }
            }
        }
    }
}
