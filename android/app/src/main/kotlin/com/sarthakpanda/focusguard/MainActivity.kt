package com.sarthakpanda.focusguard

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaPlayer
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.Display
import android.widget.Toast
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.sarthakpanda.focusguard/native"
        private const val EVENTS = "com.sarthakpanda.focusguard/events"
        private const val REQ_VPN = 4101
        private const val REQ_NOTIF = 4102
    }

    private var eventSink: EventChannel.EventSink? = null
    private var mediaPlayer: MediaPlayer? = null
    private var pendingVpnStart: Boolean = false
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableHighestRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        enableHighestRefreshRate()
    }

    private fun enableHighestRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val activeDisplay: Display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display ?: return
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay ?: return
            }
            val currentMode = activeDisplay.mode
            val bestMode = activeDisplay.supportedModes
                .filter { it.physicalWidth == currentMode.physicalWidth && it.physicalHeight == currentMode.physicalHeight }
                .maxByOrNull { it.refreshRate }
                ?: return

            val lp = window.attributes
            if (lp.preferredDisplayModeId != bestMode.modeId) {
                lp.preferredDisplayModeId = bestMode.modeId
                window.attributes = lp
            }
        } catch (_: Exception) {
            // Safely leave system default refresh rate if device restricts mode switching.
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENTS).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    FocusTimerService.onTickListener = { payload ->
                        mainHandler.post { eventSink?.success(payload) }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    FocusTimerService.onTickListener = null
                    eventSink = null
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "playPreloaderAudio" -> {
                    playPreloaderSound()
                    result.success(true)
                }
                "stopPreloaderAudio" -> {
                    stopPreloaderSound()
                    result.success(true)
                }
                "getPermissionsStatus" -> {
                    result.success(getPermissionsMap())
                }
                "requestPermission" -> {
                    val type = call.argument<String>("type") ?: ""
                    handlePermissionRequest(type)
                    result.success(true)
                }
                "getState" -> {
                    thread {
                        val json = BlocklistStore.getStateJson(applicationContext).toString()
                        if (BlocklistStore.hasAnyActiveBlockRules(applicationContext)) {
                            ensureWatchdogServiceRunning()
                        }
                        mainHandler.post { result.success(json) }
                    }
                }
                "updateSettings" -> {
                    val map = call.arguments as? Map<String, Any?> ?: emptyMap()
                    BlocklistStore.updateSettings(applicationContext, map)
                    if (map.containsKey("floating_bubble")) {
                        val i = Intent(this, FocusTimerService::class.java).apply { action = FocusTimerService.ACTION_REFRESH_BUBBLE }
                        if (BlocklistStore.prefs(this).getBoolean("is_active", false)) startService(i)
                    }
                    result.success(true)
                }
                "getDashboardSummary" -> {
                    val dayOffset = call.argument<Int>("dayOffset") ?: 6
                    val dateKey = call.argument<String>("dateKey")
                    thread {
                        val json = UsageTrackingHelper.getDashboardSummary(applicationContext, dayOffset, dateKey).toString()
                        mainHandler.post { result.success(json) }
                    }
                }
                "getAiUsage" -> {
                    val p = BlocklistStore.prefs(applicationContext)
                    val today = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
                    val month = today.substring(0, 7)
                    val reqToday = if (p.getString("ai_today_date", "") == today) p.getInt("ai_req_today", 0) else 0
                    val reqMonth = if (p.getString("ai_month_stamp", "") == month) p.getInt("ai_req_month", 0) else 0
                    val tokMonth = if (p.getString("ai_month_stamp", "") == month) p.getInt("ai_tokens_month", 0) else 0
                    result.success(mapOf(
                        "requestsToday" to reqToday,
                        "requestsMonth" to reqMonth,
                        "tokensMonth" to tokMonth
                    ))
                }
                "recordAiUsage" -> {
                    val tokens = (call.argument<Number>("tokens")?.toInt()) ?: 0
                    val p = BlocklistStore.prefs(applicationContext)
                    val today = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
                    val month = today.substring(0, 7)
                    val reqToday = (if (p.getString("ai_today_date", "") == today) p.getInt("ai_req_today", 0) else 0) + 1
                    val reqMonth = (if (p.getString("ai_month_stamp", "") == month) p.getInt("ai_req_month", 0) else 0) + 1
                    val tokMonth = (if (p.getString("ai_month_stamp", "") == month) p.getInt("ai_tokens_month", 0) else 0) + tokens.coerceAtLeast(0)
                    p.edit()
                        .putString("ai_today_date", today)
                        .putInt("ai_req_today", reqToday)
                        .putString("ai_month_stamp", month)
                        .putInt("ai_req_month", reqMonth)
                        .putInt("ai_tokens_month", tokMonth)
                        .apply()
                    result.success(mapOf(
                        "requestsToday" to reqToday,
                        "requestsMonth" to reqMonth,
                        "tokensMonth" to tokMonth
                    ))
                }
                "resetAiUsage" -> {
                    BlocklistStore.prefs(applicationContext).edit()
                        .putInt("ai_req_today", 0)
                        .putInt("ai_req_month", 0)
                        .putInt("ai_tokens_month", 0)
                        .apply()
                    result.success(true)
                }
                "getReminders" -> {
                    thread {
                        val json = BlocklistStore.getActiveRemindersJson(applicationContext).toString()
                        mainHandler.post { result.success(json) }
                    }
                }
                "addReminder" -> {
                    val title = call.argument<String>("title") ?: ""
                    val eventAtMs = (call.argument<Number>("eventAtMs")?.toLong()) ?: 0L
                    val preMin = (call.argument<Number>("preAlertMinutes")?.toInt()) ?: 5
                    val repeatDaysMask = (call.argument<Number>("repeatDaysMask")?.toInt()) ?: 0
                    thread {
                        val id = BlocklistStore.addReminder(applicationContext, title, eventAtMs, preMin, repeatDaysMask)
                        val json = BlocklistStore.getActiveRemindersJson(applicationContext).toString()
                        mainHandler.post { result.success(mapOf("id" to id, "reminders" to json)) }
                    }
                }
                "completeReminder" -> {
                    val id = (call.argument<Number>("id")?.toLong()) ?: -1L
                    thread {
                        if (id > 0L) BlocklistStore.completeReminder(applicationContext, id)
                        val json = BlocklistStore.getActiveRemindersJson(applicationContext).toString()
                        mainHandler.post { result.success(json) }
                    }
                }
                "deleteReminder" -> {
                    val id = (call.argument<Number>("id")?.toLong()) ?: -1L
                    thread {
                        if (id > 0L) BlocklistStore.deleteReminder(applicationContext, id)
                        val json = BlocklistStore.getActiveRemindersJson(applicationContext).toString()
                        mainHandler.post { result.success(json) }
                    }
                }
                "checkRemindersNow" -> {
                    thread {
                        BlocklistStore.evaluateDueReminders(applicationContext)
                        val json = BlocklistStore.getActiveRemindersJson(applicationContext).toString()
                        mainHandler.post { result.success(json) }
                    }
                }
                "getSchedules" -> {
                    thread {
                        val json = BlocklistStore.getSchedulesJson(applicationContext).toString()
                        mainHandler.post { result.success(json) }
                    }
                }
                "addSchedule" -> {
                    val label = call.argument<String>("label") ?: "App Schedule"
                    val startMin = (call.argument<Number>("startMinutes")?.toInt()) ?: (8 * 60 + 30)
                    val endMin = (call.argument<Number>("endMinutes")?.toInt()) ?: (17 * 60)
                    val daysMask = (call.argument<Number>("daysMask")?.toInt()) ?: 127
                    val pkgs = (call.argument<List<*>>("packages") ?: emptyList<Any>()).map { it.toString() }
                    thread {
                        val id = BlocklistStore.addSchedule(applicationContext, label, startMin, endMin, daysMask, pkgs)
                        ensureWatchdogServiceRunning()
                        val json = BlocklistStore.getSchedulesJson(applicationContext).toString()
                        mainHandler.post { result.success(mapOf("id" to id, "schedules" to json)) }
                    }
                }
                "toggleSchedule" -> {
                    val id = (call.argument<Number>("id")?.toLong()) ?: -1L
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    thread {
                        val ok = if (id > 0L) BlocklistStore.setScheduleEnabled(applicationContext, id, enabled) else false
                        val json = BlocklistStore.getSchedulesJson(applicationContext).toString()
                        mainHandler.post { result.success(mapOf("ok" to ok, "schedules" to json)) }
                    }
                }
                "deleteSchedule" -> {
                    val id = (call.argument<Number>("id")?.toLong()) ?: -1L
                    thread {
                        val ok = if (id > 0L) BlocklistStore.deleteSchedule(applicationContext, id) else false
                        val json = BlocklistStore.getSchedulesJson(applicationContext).toString()
                        mainHandler.post { result.success(mapOf("ok" to ok, "schedules" to json)) }
                    }
                }
                "getInstalledApps" -> {
                    thread {
                        val json = UsageTrackingHelper.getInstalledUserApps(applicationContext).toString()
                        mainHandler.post { result.success(json) }
                    }
                }
                "toggleBlockedPackage" -> {
                    val pkg = call.argument<String>("packageName") ?: ""
                    val blocked = call.argument<Boolean>("blocked") ?: true
                    val instant = call.argument<Boolean>("instant") ?: false
                    val durationMinutes = (call.argument<Number>("durationMinutes")?.toInt()) ?: 0
                    if (pkg.isNotEmpty()) {
                        if (instant) {
                            BlocklistStore.toggleManualBlockedPackage(applicationContext, pkg, blocked, durationMinutes)
                        } else {
                            BlocklistStore.toggleBlockedPackage(applicationContext, pkg, blocked)
                        }
                        if (blocked) {
                            ensureWatchdogServiceRunning()
                        }
                    }
                    result.success(true)
                }
                "refreshBlocklists" -> {
                    thread {
                        val ok = BlocklistStore.refreshRemoteBlocklists(applicationContext)
                        mainHandler.post { result.success(ok) }
                    }
                }
                "startFocus" -> {
                    val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                    val minutes = (args["minutes"] as? Number)?.toInt() ?: 45
                    val blockSocial = args["blockSocial"] as? Boolean ?: true
                    val blockAdult = args["blockAdult"] as? Boolean ?: true
                    val blockGambling = args["blockGambling"] as? Boolean ?: true
                    val blockApps = args["blockApps"] as? Boolean ?: true
                    val strictMode = args["strictMode"] as? Boolean ?: false
                    val studyYtOnly = args["studyYouTubeOnly"] as? Boolean ?: false
                    val studyTopics = args["studyTopics"] as? String ?: ""
                    val pomoEnabled = args["pomodoroEnabled"] as? Boolean ?: false
                    val pomoBreakMin = (args["pomodoroBreakMin"] as? Number)?.toInt() ?: 5
                    val customDomains = args["customDomains"] as? String ?: ""
                    val customApps = args["customApps"] as? String ?: ""

                    BlocklistStore.startFocusSession(
                        applicationContext, minutes, blockSocial, blockAdult, blockGambling,
                        blockApps, strictMode, studyYtOnly, studyTopics, pomoEnabled, pomoBreakMin,
                        customDomains, customApps
                    )

                    startTimerService()
                    val needsSiteFilter = blockSocial || blockAdult || blockGambling || customDomains.isNotBlank()
                    if (needsSiteFilter) {
                        val prep = VpnService.prepare(this)
                        if (prep != null) {
                            pendingVpnStart = true
                            @Suppress("DEPRECATION")
                            startActivityForResult(prep, REQ_VPN)
                        } else {
                            startVpnService()
                        }
                    }
                    result.success(true)
                }
                "startEmergencyBreak" -> {
                    val ok = BlocklistStore.startEmergencyBreak(applicationContext)
                    if (ok) {
                        try {
                            stopService(Intent(applicationContext, FocusVpnService::class.java).apply {
                                action = FocusVpnService.ACTION_STOP
                            })
                        } catch (_: Exception) {}
                        startTimerService()
                    }
                    result.success(ok)
                }
                "stopFocus" -> {
                    val strict = BlocklistStore.prefs(this).getBoolean("strict_mode", false)
                    if (strict) {
                        result.success(false)
                    } else {
                        val prefs = BlocklistStore.prefs(applicationContext)
                        val baseSec = prefs.getInt("selected_minutes", 45).coerceIn(1, 720) * 60
                        BlocklistStore.stopFocusSession(applicationContext, completed = false)
                        eventSink?.success(
                            mapOf(
                                "isActive" to false,
                                "isPaused" to false,
                                "remainingSeconds" to baseSec,
                                "totalSeconds" to baseSec,
                                "isBreakPhase" to false,
                                "streakDays" to prefs.getInt("streak_days", 0),
                                "completedCount" to prefs.getInt("completed_count", 0)
                            )
                        )
                        result.success(true)
                        thread {
                            try {
                                stopService(Intent(applicationContext, FocusTimerService::class.java))
                            } catch (_: Exception) {}
                            try {
                                startService(Intent(applicationContext, FocusVpnService::class.java).apply {
                                    action = FocusVpnService.ACTION_STOP
                                })
                            } catch (_: Exception) {
                                try { stopService(Intent(applicationContext, FocusVpnService::class.java)) } catch (_: Exception) {}
                            }
                        }
                    }
                }
                "pauseFocus" -> {
                    val prefs = BlocklistStore.prefs(applicationContext)
                    if (prefs.getBoolean("strict_mode", false)) {
                        result.success(false)
                    } else {
                        val rem = BlocklistStore.pauseFocusSession(applicationContext)
                        eventSink?.success(
                            mapOf(
                                "isActive" to true,
                                "isPaused" to true,
                                "remainingSeconds" to rem,
                                "totalSeconds" to prefs.getInt("total_seconds", 45 * 60),
                                "isBreakPhase" to false,
                                "streakDays" to prefs.getInt("streak_days", 0),
                                "completedCount" to prefs.getInt("completed_count", 0)
                            )
                        )
                        result.success(true)
                        thread {
                            try {
                                startService(Intent(applicationContext, FocusTimerService::class.java).apply {
                                    action = FocusTimerService.ACTION_PAUSE
                                })
                            } catch (_: Exception) {}
                        }
                    }
                }
                "resumeFocus" -> {
                    val prefs = BlocklistStore.prefs(applicationContext)
                    val endMs = BlocklistStore.resumeFocusSession(applicationContext)
                    val rem = ((endMs - System.currentTimeMillis()) / 1000L).toInt().coerceAtLeast(1)
                    eventSink?.success(
                        mapOf(
                            "isActive" to true,
                            "isPaused" to false,
                            "remainingSeconds" to rem,
                            "totalSeconds" to prefs.getInt("total_seconds", 45 * 60),
                            "isBreakPhase" to false,
                            "streakDays" to prefs.getInt("streak_days", 0),
                            "completedCount" to prefs.getInt("completed_count", 0)
                        )
                    )
                    result.success(true)
                    thread {
                        try {
                            startService(Intent(applicationContext, FocusTimerService::class.java).apply {
                                action = FocusTimerService.ACTION_RESUME
                            })
                        } catch (_: Exception) {}
                    }
                }
                "exportCsv" -> {
                    thread {
                        val path = try {
                            UsageTrackingHelper.exportCsvToDownloads(applicationContext)
                        } catch (_: Exception) { "" }
                        mainHandler.post { result.success(path) }
                    }
                }
                "clearHistory" -> {
                    thread {
                        UsageTrackingHelper.clearHistory(applicationContext)
                        mainHandler.post { result.success(true) }
                    }
                }
                "openStoreUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    if (url.isNotEmpty()) {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                        } catch (_: Exception) {}
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getPermissionsMap(): Map<String, Boolean> {
        val usageOk = UsageTrackingHelper.hasUsageStatsPermission(this)
        val vpnOk = VpnService.prepare(this) == null
        val overlayOk = Settings.canDrawOverlays(this)
        val notifOk = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else {
            NotificationManagerCompat.from(this).areNotificationsEnabled()
        }
        val batteryOk = try {
            val pm = getSystemService(POWER_SERVICE) as android.os.PowerManager
            pm.isIgnoringBatteryOptimizations(packageName)
        } catch (_: Exception) { true }
        return mapOf(
            "usageStats" to usageOk,
            "vpn" to vpnOk,
            "overlay" to overlayOk,
            "notifications" to notifOk,
            "battery" to batteryOk
        )
    }

    private fun handlePermissionRequest(type: String) {
        when (type) {
            "usageStats" -> startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            "overlay" -> startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")))
            "vpn" -> {
                val prep = VpnService.prepare(this)
                if (prep != null) {
                    @Suppress("DEPRECATION")
                    startActivityForResult(prep, REQ_VPN)
                } else {
                    Toast.makeText(this, "Site Blocker VPN permission already granted.", Toast.LENGTH_SHORT).show()
                }
            }
            "notifications" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF)
                } else {
                    startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                }
            }
            "battery" -> {
                try {
                    startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
                } catch (_: Exception) {
                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                }
            }
        }
    }

    private fun ensureWatchdogServiceRunning() {
        try {
            val i = Intent(applicationContext, FocusTimerService::class.java).apply {
                action = FocusTimerService.ACTION_ENSURE_WATCHDOG
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
        } catch (_: Exception) {}
    }

    private fun startTimerService() {
        val i = Intent(this, FocusTimerService::class.java).apply { action = FocusTimerService.ACTION_START }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
    }

    private fun startVpnService() {
        val i = Intent(this, FocusVpnService::class.java).apply { action = FocusVpnService.ACTION_START }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_VPN) {
            if (resultCode == RESULT_OK && pendingVpnStart) {
                startVpnService()
            }
            pendingVpnStart = false
        }
    }

    private fun playPreloaderSound() {
        try {
            stopPreloaderSound()
            mediaPlayer = MediaPlayer.create(this, R.raw.preloader_intro)?.apply {
                setVolume(0.5f, 0.5f)
                setOnCompletionListener {
                    try { it.release() } catch (_: Exception) {}
                    mediaPlayer = null
                }
                start()
            }
        } catch (_: Exception) {}
    }

    private fun stopPreloaderSound() {
        try {
            mediaPlayer?.let {
                if (it.isPlaying) it.stop()
                it.release()
            }
        } catch (_: Exception) {}
        mediaPlayer = null
    }

    override fun onStop() {
        try { BlocklistStore.rescheduleAllReminders(applicationContext) } catch (_: Exception) {}
        super.onStop()
    }

    override fun onDestroy() {
        stopPreloaderSound()
        FocusTimerService.onTickListener = null
        super.onDestroy()
    }
}
