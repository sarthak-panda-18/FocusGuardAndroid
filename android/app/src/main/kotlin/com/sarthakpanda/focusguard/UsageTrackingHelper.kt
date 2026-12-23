package com.sarthakpanda.focusguard

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.ContentValues
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.os.Process
import android.provider.MediaStore
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

object UsageTrackingHelper {
    private val iconCache = ConcurrentHashMap<String, String>()

    fun hasUsageStatsPermission(context: Context): Boolean {
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private data class ComponentKey(val pkg: String, val cls: String)

    private fun isExcludedSystemPackage(pkg: String): Boolean {
        val low = pkg.lowercase(Locale.US)
        return low == "com.android.systemui" || isLauncherPackage(pkg)
    }

    private fun isLauncherPackage(pkg: String): Boolean {
        val low = pkg.lowercase(Locale.US)
        return low.contains("launcher") ||
            low == "com.bbk.launcher2" ||
            low == "com.miui.home" ||
            low == "com.sec.android.app.launcher" ||
            low == "com.oppo.launcher"
    }

    fun getCurrentForegroundPackage(context: Context): String? {
        if (!hasUsageStatsPermission(context)) return null
        return try {
            val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
            val now = System.currentTimeMillis()
            val events = usm.queryEvents(now - 90_000L, now)
            val ev = UsageEvents.Event()
            var latestPkg: String? = null
            var latestTs = 0L
            while (events.hasNextEvent()) {
                events.getNextEvent(ev)
                if (ev.eventType == UsageEvents.Event.ACTIVITY_RESUMED && ev.timeStamp >= latestTs) {
                    latestTs = ev.timeStamp
                    latestPkg = ev.packageName
                } else if ((ev.eventType == UsageEvents.Event.ACTIVITY_PAUSED ||
                        ev.eventType == UsageEvents.Event.ACTIVITY_STOPPED) &&
                    ev.packageName == latestPkg &&
                    ev.timeStamp >= latestTs
                ) {
                    // Keep candidate briefly in case next activity of same package resumes right away
                }
            }
            if (latestPkg != null) return latestPkg

            // Fallback for OEM ROMs (Vivo/MIUI/ColorOS) where short-window events may lag
            val stats = usm.queryUsageStats(UsageStatsManager.INTERVAL_DAILY, now - 120_000L, now)
            stats?.maxByOrNull { it.lastTimeUsed }?.takeIf { now - it.lastTimeUsed < 15_000L }?.packageName
        } catch (_: Exception) {
            null
        }
    }

    fun classifyPackage(pkg: String, label: String): String {
        val p = pkg.lowercase(Locale.US)
        val l = label.lowercase(Locale.US)
        return when {
            p.contains("chrome") || p.contains("firefox") || p.contains("brave") || p.contains("emmx") ||
                p.contains("opera") || p.contains("sbrowser") || p.contains("vivaldi") || l.contains("browser") -> "Browsers"
            p.contains("instagram") || p.contains("whatsapp") || p.contains("telegram") || p.contains("snapchat") ||
                p.contains("twitter") || p.contains("facebook") || p.contains("reddit") || p.contains("discord") ||
                p.contains("musically") || p.contains("trill") || p.contains("pinterest") -> "Social"
            p.contains("youtube") || p.contains("netflix") || p.contains("spotify") || p.contains("hotstar") ||
                p.contains("avod") || p.contains("twitch") -> "Entertainment"
            p.contains("pubg") || p.contains("freefire") || p.contains("roblox") || p.contains("supercell") ||
                p.contains("mojang") || p.contains("game") -> "Games"
            p.contains("termux") || p.contains("code") || p.contains("studio") || p.contains("github") -> "Development"
            p.contains("docs") || p.contains("sheets") || p.contains("office") || p.contains("notion") ||
                p.contains("obsidian") || p.contains("keep") || p.contains("calendar") || p.contains("duolingo") -> "Productivity"
            else -> "Other"
        }
    }

    fun getAppIconBase64(context: Context, pkg: String): String {
        iconCache[pkg]?.let { return it }
        return try {
            val pm = context.packageManager
            val d: Drawable = pm.getApplicationIcon(pkg)
            val size = 64
            val bmp = if (d is BitmapDrawable && d.bitmap != null) {
                Bitmap.createScaledBitmap(d.bitmap, size, size, true)
            } else {
                Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also { b ->
                    val c = Canvas(b)
                    d.setBounds(0, 0, size, size)
                    d.draw(c)
                }
            }
            val bos = ByteArrayOutputStream()
            bmp.compress(Bitmap.CompressFormat.PNG, 90, bos)
            val b64 = Base64.encodeToString(bos.toByteArray(), Base64.NO_WRAP)
            iconCache[pkg] = b64
            b64
        } catch (_: Exception) {
            ""
        }
    }

    fun getDashboardSummary(context: Context, selectedDayOffset: Int = 6, customDateKey: String? = null): JSONObject {
        val granted = hasUsageStatsPermission(context)
        val blockedSet = BlocklistStore.getBlockedPackages(context)
        val manualBlockedSet = BlocklistStore.getManualBlockedPackages(context)
        val pm = context.packageManager
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager

        val cal = Calendar.getInstance()
        cal.set(Calendar.HOUR_OF_DAY, 0)
        cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        val todayStartMs = cal.timeInMillis
        val nowMs = System.currentTimeMillis()
        val weekStartMs = todayStartMs - 6L * 86_400_000L

        val dayLabels = Array(7) { "" }
        val dayKeys = Array(7) { "" }
        val dailyMsTotals = LongArray(7)
        val hourlyMsSelected = LongArray(24)
        val appMsPerDay = Array(7) { HashMap<String, Long>() }
        val appOpensSelected = HashMap<String, Int>()
        val warmApps = HashMap<String, Long>()

        val labelFmt = SimpleDateFormat("EEE", Locale.US)
        val keyFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        for (i in 0..6) {
            val c = Calendar.getInstance().apply {
                timeInMillis = todayStartMs
                add(Calendar.DAY_OF_YEAR, i - 6)
            }
            dayLabels[i] = labelFmt.format(c.time)
            dayKeys[i] = keyFmt.format(c.time)
        }

        val targetKey = customDateKey?.takeIf { it.length == 10 }
        val selIdx = if (targetKey != null) {
            val idx = dayKeys.indexOf(targetKey)
            if (idx >= 0) idx else 6
        } else {
            selectedDayOffset.coerceIn(0, 6)
        }

        val customStartMs: Long
        val customEndMs: Long
        val isCustomPastDate: Boolean
        if (targetKey != null && !dayKeys.contains(targetKey)) {
            val parsed = try { keyFmt.parse(targetKey) } catch (_: Exception) { null }
            if (parsed != null) {
                customStartMs = parsed.time
                customEndMs = minOf(nowMs, customStartMs + 86_400_000L)
                isCustomPastDate = true
            } else {
                customStartMs = weekStartMs
                customEndMs = nowMs
                isCustomPastDate = false
            }
        } else {
            customStartMs = weekStartMs
            customEndMs = nowMs
            isCustomPastDate = false
        }
        val activeDayKey = targetKey ?: dayKeys[selIdx]
        val todayKey = dayKeys[6]
        val selDayStartMs = if (isCustomPastDate) customStartMs else (todayStartMs - (6 - selIdx) * 86_400_000L)
        val selDayEndMs = minOf(nowMs, selDayStartMs + 86_400_000L)

        var customTotalMs = 0L
        val customAppMs = HashMap<String, Long>()
        var keyguardHiddenUnlocks = 0
        var screenInteractiveUnlocks = 0

        if (granted) {
            // Non-overlapping component-level (pkg, className) timeline matching Digital Wellbeing
            val lookbackMs = weekStartMs - 12L * 3_600_000L
            val events = usm.queryEvents(lookbackMs, nowMs)
            val event = UsageEvents.Event()
            val openKeys = ArrayList<ComponentKey>()
            var ownerKey: ComponentKey? = null
            var segStartMs = 0L
            var lastClosedPkg: String? = null

            fun creditSegment(pkg: String, rawStart: Long, rawEnd: Long) {
                if (isExcludedSystemPackage(pkg)) return
                if (rawEnd <= rawStart || (rawEnd - rawStart) >= 16L * 3_600_000L) return
                accumulateSpanMsMidnightSafe(rawStart, rawEnd, weekStartMs, pkg, selIdx, dailyMsTotals, hourlyMsSelected, appMsPerDay)
                if (rawStart < selDayEndMs && rawEnd >= selDayStartMs) {
                    warmApps[pkg] = rawEnd
                }
            }

            while (events.hasNextEvent()) {
                events.getNextEvent(event)
                val ts = event.timeStamp
                val pkg = event.packageName ?: ""
                val cls = event.className ?: ""
                val key = ComponentKey(pkg, cls)

                when (event.eventType) {
                    UsageEvents.Event.ACTIVITY_RESUMED -> {
                        if (isExcludedSystemPackage(pkg)) {
                            if (ownerKey != null) {
                                creditSegment(ownerKey!!.pkg, segStartMs, ts)
                                ownerKey = null
                            }
                            openKeys.clear()
                        } else if (!openKeys.contains(key)) {
                            if (ownerKey != null && ownerKey != key) {
                                creditSegment(ownerKey!!.pkg, segStartMs, ts)
                            }
                            if (!isCustomPastDate && !isLauncherPackage(pkg) && ts in selDayStartMs until selDayEndMs) {
                                val prevStop = warmApps[pkg] ?: 0L
                                if (lastClosedPkg != pkg && (prevStop == 0L || ts - prevStop > 300_000L)) {
                                    appOpensSelected[pkg] = (appOpensSelected[pkg] ?: 0) + 1
                                }
                            }
                            openKeys.add(key)
                            ownerKey = key
                            segStartMs = ts
                        }
                    }
                    UsageEvents.Event.ACTIVITY_PAUSED -> {
                        if (openKeys.remove(key) && ownerKey == key) {
                            creditSegment(key.pkg, segStartMs, ts)
                            lastClosedPkg = key.pkg
                            ownerKey = openKeys.lastOrNull()
                            segStartMs = ts
                        }
                    }
                    UsageEvents.Event.SCREEN_NON_INTERACTIVE,
                    UsageEvents.Event.KEYGUARD_SHOWN,
                    UsageEvents.Event.DEVICE_SHUTDOWN -> {
                        if (ownerKey != null) {
                            creditSegment(ownerKey!!.pkg, segStartMs, ts)
                            lastClosedPkg = ownerKey!!.pkg
                        }
                        openKeys.clear()
                        ownerKey = null
                    }
                    UsageEvents.Event.KEYGUARD_HIDDEN -> {
                        if (ts in selDayStartMs until selDayEndMs) keyguardHiddenUnlocks++
                    }
                    UsageEvents.Event.SCREEN_INTERACTIVE -> {
                        if (ts in selDayStartMs until selDayEndMs) screenInteractiveUnlocks++
                    }
                }
            }

            val isInteractiveNow = try {
                (context.getSystemService(Context.POWER_SERVICE) as PowerManager).isInteractive
            } catch (_: Exception) { true }
            if (ownerKey != null && isInteractiveNow) {
                creditSegment(ownerKey!!.pkg, segStartMs, nowMs)
            }

            if (isCustomPastDate) {
                val ce = usm.queryEvents(customStartMs - 12L * 3_600_000L, customEndMs)
                val cEvent = UsageEvents.Event()
                val cOpen = ArrayList<ComponentKey>()
                var cOwner: ComponentKey? = null
                var cSegStart = 0L
                val cWarm = HashMap<String, Long>()
                var cLastPkg: String? = null
                keyguardHiddenUnlocks = 0
                screenInteractiveUnlocks = 0

                fun creditCustom(pkg: String, rawStart: Long, rawEnd: Long) {
                    if (isExcludedSystemPackage(pkg)) return
                    val cs = maxOf(rawStart, customStartMs)
                    val ceMs = minOf(rawEnd, customEndMs)
                    if (ceMs > cs && (ceMs - cs) < 16L * 3_600_000L) {
                        val ms = ceMs - cs
                        customTotalMs += ms
                        customAppMs[pkg] = (customAppMs[pkg] ?: 0L) + ms
                        val hc = Calendar.getInstance().apply { timeInMillis = cs }
                        val hr = hc.get(Calendar.HOUR_OF_DAY).coerceIn(0, 23)
                        hourlyMsSelected[hr] += ms
                    }
                    cWarm[pkg] = rawEnd
                }

                while (ce.hasNextEvent()) {
                    ce.getNextEvent(cEvent)
                    val ts = cEvent.timeStamp
                    val pkg = cEvent.packageName ?: ""
                    val cls = cEvent.className ?: ""
                    val key = ComponentKey(pkg, cls)
                    when (cEvent.eventType) {
                        UsageEvents.Event.ACTIVITY_RESUMED -> {
                            if (isExcludedSystemPackage(pkg)) {
                                if (cOwner != null) {
                                    creditCustom(cOwner!!.pkg, cSegStart, ts)
                                    cOwner = null
                                }
                                cOpen.clear()
                            } else if (!cOpen.contains(key)) {
                                if (cOwner != null && cOwner != key) {
                                    creditCustom(cOwner!!.pkg, cSegStart, ts)
                                }
                                if (!isLauncherPackage(pkg) && ts in customStartMs until customEndMs) {
                                    val prevStop = cWarm[pkg] ?: 0L
                                    if (cLastPkg != pkg && (prevStop == 0L || ts - prevStop > 300_000L)) {
                                        appOpensSelected[pkg] = (appOpensSelected[pkg] ?: 0) + 1
                                    }
                                }
                                cOpen.add(key)
                                cOwner = key
                                cSegStart = ts
                            }
                        }
                        UsageEvents.Event.ACTIVITY_PAUSED -> {
                            if (cOpen.remove(key) && cOwner == key) {
                                creditCustom(key.pkg, cSegStart, ts)
                                cLastPkg = key.pkg
                                cOwner = cOpen.lastOrNull()
                                cSegStart = ts
                            }
                        }
                        UsageEvents.Event.SCREEN_NON_INTERACTIVE,
                        UsageEvents.Event.KEYGUARD_SHOWN,
                        UsageEvents.Event.DEVICE_SHUTDOWN -> {
                            if (cOwner != null) {
                                creditCustom(cOwner!!.pkg, cSegStart, ts)
                                cLastPkg = cOwner!!.pkg
                            }
                            cOpen.clear()
                            cOwner = null
                        }
                        UsageEvents.Event.KEYGUARD_HIDDEN -> {
                            if (ts in customStartMs until customEndMs) keyguardHiddenUnlocks++
                        }
                        UsageEvents.Event.SCREEN_INTERACTIVE -> {
                            if (ts in customStartMs until customEndMs) screenInteractiveUnlocks++
                        }
                    }
                }
            }
        }

        val activeAppsMap = if (isCustomPastDate) customAppMs else appMsPerDay[selIdx]
        // Keep exact Digital Wellbeing parity by counting visible window spans + nearest-second rounding
        val rawSelMs = if (isCustomPastDate) customTotalMs else dailyMsTotals[selIdx]
        val rawTodayMs = dailyMsTotals[6]
        val totalSecForDay = (rawSelMs + 500L) / 1000L
        var prodSec = 0L
        val topAppsJson = JSONArray()
        val sortedApps = activeAppsMap.entries.sortedByDescending { it.value }
        for ((pkg, ms) in sortedApps) {
            val sec = (ms + 500L) / 1000L
            if (sec < 3 || isLauncherPackage(pkg)) continue
            val label = try {
                val ai = pm.getApplicationInfo(pkg, 0)
                pm.getApplicationLabel(ai).toString()
            } catch (_: Exception) {
                pkg.substringAfterLast('.').replaceFirstChar { it.uppercase() }
            }
            val cat = classifyPackage(pkg, label)
            if (cat == "Productivity" || cat == "Development") prodSec += sec
            val opens = (appOpensSelected[pkg] ?: 1).coerceAtLeast(1)
            topAppsJson.put(JSONObject().apply {
                put("packageName", pkg)
                put("name", label)
                put("category", cat)
                put("seconds", sec)
                put("opens", opens)
                put("isBlocked", blockedSet.contains(pkg))
                put("isManuallyBlocked", manualBlockedSet.contains(pkg))
                put("iconBase64", getAppIconBase64(context, pkg))
            })
        }

        val db = FocusDbHelper(context).readableDatabase
        var dbUnlocks = 0
        db.rawQuery("SELECT count FROM unlock_days WHERE day = ?", arrayOf(activeDayKey)).use { cur ->
            if (cur.moveToFirst()) dbUnlocks = cur.getInt(0)
        }
        val usageUnlocks = if (keyguardHiddenUnlocks > 0) keyguardHiddenUnlocks else screenInteractiveUnlocks
        val unlocks = maxOf(usageUnlocks, dbUnlocks)
        val prodPercent = if (totalSecForDay > 0) ((prodSec * 100.0) / totalSecForDay).toInt().coerceIn(0, 100) else 0

        val dailySeconds = LongArray(7) { (dailyMsTotals[it] + 500L) / 1000L }
        val hourlySeconds = LongArray(24) { (hourlyMsSelected[it] + 500L) / 1000L }
        val todayTotalSec = (rawTodayMs + 500L) / 1000L

        return JSONObject().apply {
            put("hasUsagePermission", granted)
            put("selectedDayOffset", selIdx)
            put("selectedDateKey", activeDayKey)
            put("todayDateKey", todayKey)
            put("isToday", activeDayKey == todayKey)
            put("isCustomPastDate", isCustomPastDate)
            put("todayTotalSeconds", todayTotalSec)
            put("selectedTotalSeconds", totalSecForDay)
            put("workDevPercent", prodPercent)
            put("unlockCount", unlocks)
            put("dailyLabels", JSONArray(dayLabels.toList()))
            put("dailySeconds", JSONArray(dailySeconds.toList()))
            put("hourlySeconds", JSONArray(hourlySeconds.toList()))
            put("topApps", topAppsJson)
        }
    }

    private fun accumulateSpanMsMidnightSafe(
        rawStartMs: Long,
        rawEndMs: Long,
        weekStartMs: Long,
        pkg: String,
        selIdx: Int,
        dailyMsTotals: LongArray,
        hourlyMsSelected: LongArray,
        appMsPerDay: Array<HashMap<String, Long>>
    ) {
        var cursor = maxOf(rawStartMs, weekStartMs)
        val endMs = rawEndMs
        while (cursor < endMs) {
            val dayOffsetFromWeek = ((cursor - weekStartMs) / 86_400_000L).toInt()
            if (dayOffsetFromWeek !in 0..6) {
                val nextDayStart = weekStartMs + (dayOffsetFromWeek + 1) * 86_400_000L
                cursor = maxOf(cursor + 1000L, nextDayStart)
                continue
            }
            val dayStart = weekStartMs + dayOffsetFromWeek * 86_400_000L
            val nextMidnight = dayStart + 86_400_000L
            val segEnd = minOf(endMs, nextMidnight)
            val ms = (segEnd - cursor).coerceAtLeast(0L)
            dailyMsTotals[dayOffsetFromWeek] += ms
            appMsPerDay[dayOffsetFromWeek][pkg] = (appMsPerDay[dayOffsetFromWeek][pkg] ?: 0L) + ms
            if (dayOffsetFromWeek == selIdx) {
                val c = Calendar.getInstance().apply { timeInMillis = cursor }
                val hr = c.get(Calendar.HOUR_OF_DAY).coerceIn(0, 23)
                hourlyMsSelected[hr] += ms
            }
            cursor = nextMidnight
        }
    }

    fun getInstalledUserApps(context: Context): JSONArray {
        val pm = context.packageManager
        val blockedSet = BlocklistStore.getBlockedPackages(context)
        val manualBlockedSet = BlocklistStore.getManualBlockedPackages(context)
        val apps = pm.getInstalledApplications(PackageManager.GET_META_DATA)
            .filter { ai ->
                ai.packageName != context.packageName &&
                    pm.getLaunchIntentForPackage(ai.packageName) != null &&
                    (ai.flags and ApplicationInfo.FLAG_SYSTEM == 0 || blockedSet.contains(ai.packageName))
            }
            .sortedBy { pm.getApplicationLabel(it).toString().lowercase(Locale.US) }

        val arr = JSONArray()
        for (ai in apps.take(80)) {
            val label = pm.getApplicationLabel(ai).toString()
            arr.put(JSONObject().apply {
                put("packageName", ai.packageName)
                put("name", label)
                put("category", classifyPackage(ai.packageName, label))
                put("isBlocked", blockedSet.contains(ai.packageName))
                put("iconBase64", getAppIconBase64(context, ai.packageName))
            })
        }
        return arr
    }

    fun exportCsvToDownloads(context: Context): String {
        val summary = getDashboardSummary(context, 6)
        val sb = StringBuilder()
        sb.appendLine("Type,Name,Category,Opens,DurationSeconds")
        val apps = summary.getJSONArray("topApps")
        for (i in 0 until apps.length()) {
            val o = apps.getJSONObject(i)
            sb.appendLine("App,\"${o.getString("name").replace("\"", "")}\",${o.getString("category")},${o.optInt("opens", 1)},${o.getLong("seconds")}")
        }
        val fileName = "FocusGuard_Usage_${SimpleDateFormat("yyyyMMdd_HHmm", Locale.US).format(Date())}.csv"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val cv = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, "text/csv")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            }
            val uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv)
            if (uri != null) {
                context.contentResolver.openOutputStream(uri)?.use { it.write(sb.toString().toByteArray()) }
                return "Downloads/$fileName"
            }
        }
        val out = File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), fileName)
        out.writeText(sb.toString())
        return out.absolutePath
    }

    fun clearHistory(context: Context) {
        val db = FocusDbHelper(context).writableDatabase
        db.delete("unlock_days", null, null)
        db.delete("site_visits", null, null)
        db.delete("focus_sessions", null, null)
    }
}
