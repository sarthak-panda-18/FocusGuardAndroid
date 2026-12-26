package com.sarthakpanda.focusguard

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowManager
import android.widget.TextView
import androidx.core.app.NotificationCompat

class FocusTimerService : Service() {
    companion object {
        const val ACTION_START = "com.sarthakpanda.focusguard.TIMER_START"
        const val ACTION_PAUSE = "com.sarthakpanda.focusguard.TIMER_PAUSE"
        const val ACTION_RESUME = "com.sarthakpanda.focusguard.TIMER_RESUME"
        const val ACTION_STOP = "com.sarthakpanda.focusguard.TIMER_STOP"
        const val ACTION_REFRESH_BUBBLE = "com.sarthakpanda.focusguard.REFRESH_BUBBLE"
        const val ACTION_ENSURE_WATCHDOG = "com.sarthakpanda.focusguard.ENSURE_WATCHDOG"
        private const val CHANNEL_TIMER = "focusguard_timer"
        private const val CHANNEL_ALERTS = "focusguard_alerts"
        private const val NOTIF_TIMER_ID = 2001
        private const val NOTIF_ALERT_ID = 2004

        @Volatile
        var onTickListener: ((Map<String, Any>) -> Unit)? = null
    }

    private val handler = Handler(Looper.getMainLooper())
    private var bubbleView: TextView? = null
    private var lockOverlayView: android.view.View? = null
    private var wm: WindowManager? = null
    private var lastWatchdogTriggerMs = 0L

    private val watchdogRunnable = object : Runnable {
        override fun run() {
            val isEmergency = BlocklistStore.prefs(applicationContext).getBoolean("is_emergency_break", false)
            val hasRules = !isEmergency && BlocklistStore.hasAnyActiveBlockRules(applicationContext)
            if (hasRules) {
                val now = System.currentTimeMillis()
                val fgPkg = UsageTrackingHelper.getCurrentForegroundPackage(applicationContext)
                if (fgPkg != null && fgPkg != packageName && now - lastWatchdogTriggerMs >= 300L) {
                    val reason = BlocklistStore.getPackageBlockReason(applicationContext, fgPkg)
                    if (reason != null) {
                        lastWatchdogTriggerMs = now
                        val label = try {
                            packageManager.getApplicationLabel(packageManager.getApplicationInfo(fgPkg, 0)).toString()
                        } catch (_: Exception) { fgPkg }
                        enforceBlockOverlay(label, reason)
                    }
                }
                handler.postDelayed(this, 220L)
            } else {
                removeLockOverlay()
                handler.postDelayed(this, 1000L)
            }
        }
    }

    private fun enforceBlockOverlay(label: String, reason: String) {
        // Strictly kick blocked app back to Home immediately
        try {
            val homeIntent = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_HOME)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
            }
            startActivity(homeIntent)
        } catch (_: Exception) {}

        // Direct WindowManager overlay bypasses OEM (Vivo/Xiaomi/Oppo) Background Activity Launch blocks!
        if (Settings.canDrawOverlays(this)) {
            showDirectLockOverlay(label, reason)
        }
        val i = Intent(applicationContext, LockOverlayActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_NO_HISTORY
            )
            putExtra("blocked_target", label)
            putExtra("blocked_reason", reason)
        }
        try { startActivity(i) } catch (_: Exception) {}
    }

    private fun showDirectLockOverlay(target: String, reason: String) {
        if (lockOverlayView != null) return
        try {
            val windowMgr = (wm ?: (getSystemService(WINDOW_SERVICE) as WindowManager)).also { wm = it }
            val container = android.widget.LinearLayout(this).apply {
                orientation = android.widget.LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                setPadding(64, 64, 64, 64)
                setBackgroundColor(Color.parseColor("#FA0E0A08"))
            }
            val card = android.widget.LinearLayout(this).apply {
                orientation = android.widget.LinearLayout.VERTICAL
                gravity = Gravity.CENTER_HORIZONTAL
                setPadding(60, 64, 60, 56)
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#18110D"))
                    setStroke(2, Color.parseColor("#33251D"))
                    cornerRadius = 56f
                }
            }
            val brand = TextView(this).apply {
                text = "Focus-Guard"
                textSize = 12f
                letterSpacing = 0.08f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#FF9B42"))
                gravity = Gravity.CENTER
                setPadding(0, 0, 0, 20)
            }
            val title = TextView(this).apply {
                text = "$target is paused"
                textSize = 23f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.parseColor("#F5EDE6"))
                gravity = Gravity.CENTER
            }
            val subtitle = TextView(this).apply {
                text = "Stay focused — you can open it when you're done."
                textSize = 14f
                setTextColor(Color.parseColor("#A69589"))
                gravity = Gravity.CENTER
                setPadding(0, 14, 0, 10)
            }
            val detail = TextView(this).apply {
                text = reason
                textSize = 12f
                setTextColor(Color.parseColor("#75665C"))
                gravity = Gravity.CENTER
                setPadding(0, 0, 0, 40)
            }
            val btn = android.widget.Button(this).apply {
                text = "Go to Home"
                isAllCaps = false
                textSize = 15f
                setTypeface(null, Typeface.BOLD)
                setTextColor(Color.WHITE)
                setPadding(64, 28, 64, 28)
                background = GradientDrawable(
                    GradientDrawable.Orientation.LEFT_RIGHT,
                    intArrayOf(Color.parseColor("#C2410C"), Color.parseColor("#FF8A1F"))
                ).apply {
                    cornerRadius = 999f
                }
                setOnClickListener {
                    removeLockOverlay()
                    try {
                        startActivity(Intent(Intent.ACTION_MAIN).apply {
                            addCategory(Intent.CATEGORY_HOME)
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        })
                    } catch (_: Exception) {}
                }
            }
            card.addView(brand)
            card.addView(title)
            card.addView(subtitle)
            card.addView(detail)
            card.addView(btn, android.widget.LinearLayout.LayoutParams(
                android.widget.LinearLayout.LayoutParams.MATCH_PARENT,
                android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
            ))
            container.addView(card, android.widget.LinearLayout.LayoutParams(
                android.widget.LinearLayout.LayoutParams.MATCH_PARENT,
                android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
            ))

            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT
            )
            windowMgr.addView(container, params)
            lockOverlayView = container
        } catch (_: Exception) {}
    }

    private fun removeLockOverlay() {
        val v = lockOverlayView ?: return
        try { wm?.removeView(v) } catch (_: Exception) {}
        lockOverlayView = null
    }

    private val tickRunnable = object : Runnable {
        override fun run() {
            val prefs = BlocklistStore.prefs(applicationContext)
            val active = prefs.getBoolean("is_active", false)

            BlocklistStore.evaluateDueReminders(applicationContext)

            if (active) {
                val paused = prefs.getBoolean("is_paused", false)
                if (paused) {
                    val pausedRemain = prefs.getInt("paused_remaining_sec", 0).coerceAtLeast(0)
                    updateNotification(pausedRemain, isBreak = false, isPaused = true)
                    updateBubbleText(pausedRemain, isBreak = false, isPaused = true)
                    broadcastState(pausedRemain, true, isBreak = false, isPaused = true)
                    handler.postDelayed(this, 1000L)
                    return
                }

                val endMs = prefs.getLong("end_time_ms", 0L)
                val remainSec = ((endMs - System.currentTimeMillis()) / 1000L).toInt()
                if (remainSec <= 0) {
                    val isEmergency = prefs.getBoolean("is_emergency_break", false)
                    val pomo = prefs.getBoolean("pomodoro_enabled", false)
                    val isBreak = prefs.getBoolean("is_break_phase", false)
                    if (isEmergency) {
                        BlocklistStore.endEmergencyBreakAndResumeStrict(applicationContext)
                        ensureVpnStartedIfPrepared()
                    } else if (pomo && !isBreak) {
                        val breakMin = prefs.getInt("pomodoro_break_min", 5).coerceIn(1, 60)
                        prefs.edit()
                            .putBoolean("is_break_phase", true)
                            .putLong("end_time_ms", System.currentTimeMillis() + breakMin * 60_000L)
                            .putInt("total_seconds", breakMin * 60)
                            .apply()
                        stopService(Intent(applicationContext, FocusVpnService::class.java).apply { action = FocusVpnService.ACTION_STOP })
                    } else if (pomo && isBreak) {
                        val workMin = prefs.getInt("selected_minutes", 45).coerceIn(1, 720)
                        prefs.edit()
                            .putBoolean("is_break_phase", false)
                            .putLong("end_time_ms", System.currentTimeMillis() + workMin * 60_000L)
                            .putInt("total_seconds", workMin * 60)
                            .apply()
                        ensureVpnStartedIfPrepared()
                    } else {
                        BlocklistStore.stopFocusSession(applicationContext, completed = true)
                        stopService(Intent(applicationContext, FocusVpnService::class.java).apply { action = FocusVpnService.ACTION_STOP })
                        showCompletionNotification()
                        broadcastState(0, false, false, false)
                        removeBubble()
                        removeLockOverlay()
                        stopSelfClean()
                        return
                    }
                } else {
                    val isBreak = prefs.getBoolean("is_break_phase", false)
                    updateNotification(remainSec, isBreak, false)
                    updateBubbleText(remainSec, isBreak, false)
                    broadcastState(remainSec, true, isBreak, false)
                }
            } else {
                broadcastState(0, false, false, false)
                removeBubble()
                if (!BlocklistStore.hasAnyActiveBlockRules(applicationContext)) {
                    removeLockOverlay()
                    stopSelfClean()
                    return
                }
            }

            handler.postDelayed(this, 1000L)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannels()
        when (intent?.action) {
            ACTION_PAUSE -> {
                val rem = BlocklistStore.pauseFocusSession(applicationContext)
                stopService(Intent(applicationContext, FocusVpnService::class.java).apply { action = FocusVpnService.ACTION_STOP })
                removeLockOverlay()
                updateNotification(rem, isBreak = false, isPaused = true)
                updateBubbleText(rem, isBreak = false, isPaused = true)
                broadcastState(rem, true, isBreak = false, isPaused = true)
                return START_STICKY
            }
            ACTION_RESUME -> {
                val endMs = BlocklistStore.resumeFocusSession(applicationContext)
                val rem = ((endMs - System.currentTimeMillis()) / 1000L).toInt().coerceAtLeast(1)
                val prefs = BlocklistStore.prefs(applicationContext)
                val needsSiteFilter = prefs.getBoolean("block_social", true) ||
                    prefs.getBoolean("block_adult", true) ||
                    prefs.getBoolean("block_gambling", true) ||
                    !prefs.getString("custom_domains", "").isNullOrBlank()
                if (needsSiteFilter) ensureVpnStartedIfPrepared()
                handler.removeCallbacks(watchdogRunnable)
                handler.postDelayed(watchdogRunnable, 200L)
                updateNotification(rem, isBreak = false, isPaused = false)
                broadcastState(rem, true, isBreak = false, isPaused = false)
                return START_STICKY
            }
            ACTION_STOP -> {
                val strict = BlocklistStore.prefs(applicationContext).getBoolean("strict_mode", false)
                if (!strict) {
                    BlocklistStore.stopFocusSession(applicationContext, completed = false)
                    stopService(Intent(applicationContext, FocusVpnService::class.java).apply { action = FocusVpnService.ACTION_STOP })
                    broadcastState(0, false, false, false)
                    removeBubble()
                    removeLockOverlay()
                    stopSelfClean()
                }
                return START_NOT_STICKY
            }
            ACTION_REFRESH_BUBBLE -> {
                syncBubble()
                return START_STICKY
            }
            ACTION_ENSURE_WATCHDOG -> {
                val notif = buildTimerNotification(0, false)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    startForeground(NOTIF_TIMER_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
                } else {
                    startForeground(NOTIF_TIMER_ID, notif)
                }
                handler.removeCallbacks(watchdogRunnable)
                handler.postDelayed(watchdogRunnable, 150L)
                return START_STICKY
            }
        }

        val notif = buildTimerNotification(0, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIF_TIMER_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_TIMER_ID, notif)
        }

        syncBubble()
        handler.removeCallbacks(tickRunnable)
        handler.post(tickRunnable)
        handler.removeCallbacks(watchdogRunnable)
        handler.postDelayed(watchdogRunnable, 300L)
        return START_STICKY
    }

    private fun ensureVpnStartedIfPrepared() {
        val prep = android.net.VpnService.prepare(applicationContext)
        if (prep == null) {
            val i = Intent(applicationContext, FocusVpnService::class.java).apply { action = FocusVpnService.ACTION_START }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
        }
    }

    private fun broadcastState(remainSec: Int, active: Boolean, isBreak: Boolean, isPaused: Boolean = false) {
        val prefs = BlocklistStore.prefs(applicationContext)
        onTickListener?.invoke(mapOf(
            "isActive" to active,
            "isPaused" to isPaused,
            "remainingSeconds" to remainSec,
            "totalSeconds" to prefs.getInt("total_seconds", 45 * 60),
            "isBreakPhase" to isBreak,
            "streakDays" to prefs.getInt("streak_days", 0),
            "completedCount" to prefs.getInt("completed_count", 0)
        ))
    }

    private fun syncBubble() {
        val show = BlocklistStore.prefs(applicationContext).getBoolean("floating_bubble", false) &&
            BlocklistStore.prefs(applicationContext).getBoolean("is_active", false) &&
            Settings.canDrawOverlays(this)
        if (!show) {
            removeBubble()
            return
        }
        if (bubbleView != null) return

        wm = getSystemService(WINDOW_SERVICE) as WindowManager
        val tv = TextView(this).apply {
            text = "Focus"
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#F6F4F1"))
            setPadding(28, 16, 28, 16)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#EA1A100B"))
                setStroke(2, Color.parseColor("#10B981"))
                cornerRadius = 999f
            }
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = 36
            y = 220
        }

        var downX = 0f; var downY = 0f; var startX = 0; var startY = 0; var moved = false
        tv.setOnTouchListener { _, ev ->
            when (ev.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = ev.rawX; downY = ev.rawY
                    startX = params.x; startY = params.y
                    moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (ev.rawX - downX).toInt()
                    val dy = (ev.rawY - downY).toInt()
                    if (kotlin.math.abs(dx) > 8 || kotlin.math.abs(dy) > 8) moved = true
                    params.x = startX + dx
                    params.y = startY + dy
                    try { wm?.updateViewLayout(tv, params) } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        startActivity(Intent(this, MainActivity::class.java).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        })
                    }
                    true
                }
                else -> false
            }
        }
        try {
            wm?.addView(tv, params)
            bubbleView = tv
        } catch (_: Exception) {}
    }

    private fun updateBubbleText(remainSec: Int, isBreak: Boolean, isPaused: Boolean = false) {
        val tv = bubbleView ?: return
        val m = remainSec / 60
        val s = remainSec % 60
        tv.text = when {
            isPaused -> String.format("Paused %02d:%02d", m, s)
            isBreak -> String.format("Break %02d:%02d", m, s)
            else -> String.format("● %02d:%02d", m, s)
        }
    }

    private fun removeBubble() {
        val tv = bubbleView ?: return
        try { wm?.removeView(tv) } catch (_: Exception) {}
        bubbleView = null
    }

    private fun updateNotification(remainSec: Int, isBreak: Boolean, isPaused: Boolean = false) {
        val nm = getSystemService(NotificationManager::class.java)
        nm.notify(NOTIF_TIMER_ID, buildTimerNotification(remainSec, isBreak, isPaused))
    }

    private fun buildTimerNotification(remainSec: Int, isBreak: Boolean, isPaused: Boolean = false): Notification {
        val m = remainSec / 60
        val s = remainSec % 60
        val title = when {
            isPaused -> "Focus-Guard • Paused"
            isBreak -> "Focus-Guard • Break Time"
            else -> "Focus-Guard • Focus Mode Active"
        }
        val body = if (remainSec > 0) String.format("%02d:%02d remaining", m, s) else "Starting focus session..."
        val openPi = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val b = NotificationCompat.Builder(this, CHANNEL_TIMER)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(openPi)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)

        if (!BlocklistStore.prefs(this).getBoolean("strict_mode", false)) {
            if (isPaused) {
                val resumePi = PendingIntent.getService(
                    this, 2,
                    Intent(this, FocusTimerService::class.java).apply { action = ACTION_RESUME },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                b.addAction(0, "Resume", resumePi)
            } else if (remainSec > 0) {
                val pausePi = PendingIntent.getService(
                    this, 2,
                    Intent(this, FocusTimerService::class.java).apply { action = ACTION_PAUSE },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                b.addAction(0, "Pause", pausePi)
            }
            val stopPi = PendingIntent.getService(
                this, 1,
                Intent(this, FocusTimerService::class.java).apply { action = ACTION_STOP },
                PendingIntent.FLAG_IMMUTABLE
            )
            b.addAction(0, "Stop", stopPi)
        }
        return b.build()
    }

    private fun showCompletionNotification() {
        val nm = getSystemService(NotificationManager::class.java)
        val n = NotificationCompat.Builder(this, CHANNEL_ALERTS)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Focus Session Complete!")
            .setContentText("Great work — your focus streak has been updated.")
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .build()
        nm.notify(NOTIF_ALERT_ID, n)
    }

    private fun ensureChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel(CHANNEL_TIMER, "Focus Session Timer", NotificationManager.IMPORTANCE_LOW))
            nm.createNotificationChannel(NotificationChannel(CHANNEL_ALERTS, "Focus Completion & Alerts", NotificationManager.IMPORTANCE_HIGH))
        }
    }

    private fun stopSelfClean() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        val prefs = BlocklistStore.prefs(applicationContext)
        BlocklistStore.rescheduleAllReminders(applicationContext)
        if (prefs.getBoolean("is_active", false) &&
            (prefs.getBoolean("is_paused", false) || prefs.getLong("end_time_ms", 0L) > System.currentTimeMillis())
        ) {
            scheduleSelfRestart(Intent(applicationContext, FocusTimerService::class.java).apply { action = ACTION_START }, 301)
            val needsVpn = !prefs.getBoolean("is_paused", false) && (
                prefs.getBoolean("block_social", true) ||
                    prefs.getBoolean("block_adult", true) ||
                    prefs.getBoolean("block_gambling", true) ||
                    !prefs.getString("custom_domains", "").isNullOrBlank()
                )
            if (needsVpn && android.net.VpnService.prepare(applicationContext) == null) {
                scheduleSelfRestart(Intent(applicationContext, FocusVpnService::class.java).apply { action = FocusVpnService.ACTION_START }, 302)
            }
        }
    }

    private fun scheduleSelfRestart(serviceIntent: Intent, requestCode: Int) {
        try {
            val am = getSystemService(ALARM_SERVICE) as android.app.AlarmManager
            val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                PendingIntent.getForegroundService(applicationContext, requestCode, serviceIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            } else {
                PendingIntent.getService(applicationContext, requestCode, serviceIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            }
            val triggerAt = System.currentTimeMillis() + 650L
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, triggerAt, pi)
            } else {
                am.set(android.app.AlarmManager.RTC_WAKEUP, triggerAt, pi)
            }
        } catch (_: Exception) {}
    }

    override fun onDestroy() {
        handler.removeCallbacks(tickRunnable)
        handler.removeCallbacks(watchdogRunnable)
        removeBubble()
        removeLockOverlay()
        super.onDestroy()
    }
}
