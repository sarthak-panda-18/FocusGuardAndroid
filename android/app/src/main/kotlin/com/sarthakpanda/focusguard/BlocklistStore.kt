package com.sarthakpanda.focusguard

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

enum class BlockCategory(val key: String, val remoteUrl: String) {
    SOCIAL("social", "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/social-only/hosts"),
    ADULT("adult", "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/porn-only/hosts"),
    GAMBLING("gambling", "https://raw.githubusercontent.com/StevenBlack/hosts/master/alternates/gambling-only/hosts")
}

data class EventReminder(
    val id: Long,
    val title: String,
    val eventAtMs: Long,
    val preAlertMinutes: Int,
    val preAlertSent: Boolean,
    val dueAlertSent: Boolean,
    val completed: Boolean,
    val repeatDaysMask: Int = 0
)

data class AppSchedule(
    val id: Long,
    val label: String,
    val startMinutes: Int,
    val endMinutes: Int,
    val daysMask: Int,
    val packages: List<String>,
    val enabled: Boolean
)

class FocusDbHelper(context: Context) : SQLiteOpenHelper(context, "focusguard.db", null, 4) {
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE IF NOT EXISTS unlock_days (day TEXT PRIMARY KEY, count INTEGER NOT NULL)")
        db.execSQL("CREATE TABLE IF NOT EXISTS site_visits (day TEXT NOT NULL, domain TEXT NOT NULL, category TEXT NOT NULL, seconds INTEGER NOT NULL, visits INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(day, domain))")
        db.execSQL("CREATE TABLE IF NOT EXISTS focus_sessions (id INTEGER PRIMARY KEY AUTOINCREMENT, started_at INTEGER NOT NULL, minutes INTEGER NOT NULL, completed INTEGER NOT NULL)")
        db.execSQL("CREATE TABLE IF NOT EXISTS reminders (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, event_at_ms INTEGER NOT NULL, pre_alert_minutes INTEGER NOT NULL DEFAULT 5, pre_alert_sent INTEGER NOT NULL DEFAULT 0, due_alert_sent INTEGER NOT NULL DEFAULT 0, completed INTEGER NOT NULL DEFAULT 0, repeat_days_mask INTEGER NOT NULL DEFAULT 0)")
        db.execSQL("CREATE TABLE IF NOT EXISTS schedules (id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL, start_minutes INTEGER NOT NULL, end_minutes INTEGER NOT NULL, days_mask INTEGER NOT NULL DEFAULT 127, packages TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        if (oldVersion < 2) {
            try { db.execSQL("ALTER TABLE site_visits ADD COLUMN visits INTEGER NOT NULL DEFAULT 1") } catch (_: Exception) {}
            db.execSQL("CREATE TABLE IF NOT EXISTS reminders (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, event_at_ms INTEGER NOT NULL, pre_alert_minutes INTEGER NOT NULL DEFAULT 5, pre_alert_sent INTEGER NOT NULL DEFAULT 0, due_alert_sent INTEGER NOT NULL DEFAULT 0, completed INTEGER NOT NULL DEFAULT 0, repeat_days_mask INTEGER NOT NULL DEFAULT 0)")
        }
        if (oldVersion < 3) {
            db.execSQL("CREATE TABLE IF NOT EXISTS schedules (id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL, start_minutes INTEGER NOT NULL, end_minutes INTEGER NOT NULL, days_mask INTEGER NOT NULL DEFAULT 127, packages TEXT NOT NULL, enabled INTEGER NOT NULL DEFAULT 1)")
        }
        if (oldVersion < 4) {
            try { db.execSQL("ALTER TABLE reminders ADD COLUMN repeat_days_mask INTEGER NOT NULL DEFAULT 0") } catch (_: Exception) {}
        }
    }
}

object BlocklistStore {
    private const val PREFS = "focusguard_prefs"
    private val cachedDomains = ConcurrentHashMap<BlockCategory, Set<String>>()
    @Volatile
    private var activeDomainSet: Set<String> = emptySet()

    private val seedDomains = mapOf(
        BlockCategory.SOCIAL to listOf(
            "facebook.com", "m.facebook.com", "fb.com", "fbcdn.net",
            "instagram.com", "www.instagram.com", "m.instagram.com", "i.instagram.com",
            "graph.instagram.com", "edge-chat.instagram.com", "cdninstagram.com",
            "scontent.cdninstagram.com", "static.cdninstagram.com",
            "twitter.com", "x.com", "tiktok.com", "m.tiktok.com", "snapchat.com",
            "reddit.com", "old.reddit.com", "new.reddit.com", "pinterest.com", "tumblr.com",
            "discord.com", "discordapp.com", "web.whatsapp.com", "web.telegram.org",
            "t.me", "threads.net", "threads.com", "9gag.com", "twitch.tv", "bsky.app"
        ),
        BlockCategory.ADULT to listOf(
            "pornhub.com", "rt.pornhub.com", "xvideos.com", "xvideos2.com", "xvideos3.com", "xvideos.desi",
            "xnxx.com", "xnxx2.com", "xnxx3.com", "xnxx.tv", "xhamster.com", "xhamster2.com",
            "xhamster19.com", "xhamster42.desi", "xhamster.desi", "redtube.com", "youporn.com",
            "onlyfans.com", "fansly.com", "chaturbate.com", "stripchat.com", "spankbang.com",
            "eporner.com", "hqporner.com", "tnaflix.com", "tube8.com", "youjizz.com", "brazzers.com",
            "bangbros.com", "naughtyamerica.com", "realitykings.com", "motherless.com", "beeg.com",
            "txxx.com", "drtuber.com", "thumbzilla.com", "sunporno.com", "porn.com", "sex.com",
            "cam4.com", "bongacams.com", "livejasmin.com", "myfreecams.com", "camsoda.com",
            "rule34.xxx", "nhentai.net", "hanime.tv", "hentaihaven.xxx", "e-hentai.org",
            "literotica.com", "fapello.com", "simpcity.su", "indianpornvideos.com", "desipapa.com",
            "fsiblog.com", "fsiblog3.com", "desisexy.com", "kamababa.desi", "hindiporn.com",
            "masahub.net", "malluporn.org", "sexvid.xxx", "bhabhiporn.com", "antarvasna.com"
        ),
        BlockCategory.GAMBLING to listOf(
            "bet365.com", "stake.com", "stake.us", "stake.bet", "stake.games", "draftkings.com",
            "fanduel.com", "1xbet.com", "1xbet.in", "betway.com", "betway.in", "888casino.com",
            "pokerstars.com", "williamhill.com", "betfair.com", "bovada.lv", "betmgm.com", "unibet.com",
            "ladbrokes.com", "paddypower.com", "roobet.com", "rollbit.com", "duelbits.com", "bc.game",
            "parimatch.com", "parimatch.in", "dafabet.com", "dafabet.in", "mostbet.com", "mostbet.in",
            "melbet.com", "10cric.com", "lotus365.com", "lotus365.in", "fairplay.club",
            "4rabet.com", "rajbet.com", "pin-up.casino", "betwinner.com", "satbet.com",
            "kheloyar.net", "jungleerummy.com", "rummycircle.com", "a23.com", "pokerbaazi.com",
            "adda52.com", "dream11.com", "my11circle.com", "mpl.live", "winzogames.com",
            "zupee.com", "indiabet.com", "mahadevbook.com", "reddyanna.com", "casinodays.com",
            "leovegas.com", "22bet.com", "linebet.com", "megapari.com", "fun88.com", "91club.com"
        )
    )

    val socialAppPackages = setOf(
        "com.whatsapp",
        "com.whatsapp.w4b",
        "com.discord",
        "org.telegram.messenger",
        "org.thoughtcrime.securesms",
        "com.viber.voip",
        "com.instagram.android",
        "com.instagram.lite",
        "com.instagram.barcelona",
        "com.zhiliaoapp.musically",
        "com.zhiliaoapp.musically.go",
        "com.ss.android.ugc.trill",
        "com.facebook.katana",
        "com.facebook.lite",
        "com.facebook.orca",
        "com.twitter.android",
        "com.snapchat.android",
        "com.reddit.frontpage",
        "com.pinterest",
        "tv.twitch.android.app",
        "in.mohalla.sharechat",
        "in.mohalla.video"
    )

    val defaultDistractingPackages = socialAppPackages + setOf(
        "com.netflix.mediaclient",
        "in.startv.hotstar",
        "com.amazon.avod.thirdpartyclient",
        "com.pubg.imobile",
        "com.dts.freefireth",
        "com.supercell.clashofclans",
        "com.supercell.clashroyale",
        "com.roblox.client",
        "com.mojang.minecraftpe"
    )

    private val titleKeywords = mapOf(
        BlockCategory.SOCIAL to listOf(
            "facebook", "instagram", "tiktok", "reddit", "twitter", "snapchat", "threads",
            "pinterest", "9gag", "twitch", "bluesky", "whatsapp", "messenger", "telegram", "discord"
        ),
        BlockCategory.ADULT to listOf(
            "pornhub", "xvideos", "xnxx", "xhamster", "redtube", "youporn", "onlyfans", "fansly",
            "chaturbate", "stripchat", "spankbang", "eporner", "hqporner", "tnaflix", "tube8",
            "youjizz", "brazzers", "bangbros", "naughtyamerica", "realitykings", "motherless",
            "beeg", "txxx", "drtuber", "thumbzilla", "cam4", "bongacams", "livejasmin",
            "myfreecams", "camsoda", "rule34", "rule 34", "nhentai", "hanime", "hentai",
            "e-hentai", "literotica", "fapello", "simpcity", "porn", "xxx",
            "fsiblog", "desipapa", "kamababa", "desisexy", "masahub", "malluporn", "antarvasna", "bhabhi",
            "indianpornvideos", "hindiporn", "bhabhiporn", "sexvid"
        ),
        BlockCategory.GAMBLING to listOf(
            "bet365", "stake", "draftkings", "fanduel", "1xbet", "betway", "888casino",
            "pokerstars", "williamhill", "betfair", "bovada", "betmgm", "unibet", "roobet",
            "rollbit", "bc.game", "duelbits", "parimatch", "dafabet", "mostbet", "melbet",
            "10cric", "lotus365", "fairplay", "4rabet", "rajbet", "pin-up", "betwinner",
            "satbet", "kheloyar", "dream11", "my11circle", "mpl", "jungleerummy", "rummycircle",
            "pokerbaazi", "adda52", "winzo", "zupee", "indiabet", "mahadev", "reddy anna",
            "casinodays", "leovegas", "22bet", "linebet", "megapari", "fun88", "91 club",
            "sports betting", "casino", "roulette", "blackjack", "satta", "matka", "fantasy cricket"
        )
    )

    private val youtubeStudyKeywords = listOf(
        "lecture", "class", "course", "tutorial", "lesson", "chapter", "module", "unit ",
        "syllabus", "exam", "revision", "notes", "question paper", "solution", "solved",
        "explained", "concept", "fundamentals", "introduction to", "roadmap", "bootcamp",
        "workshop", "seminar", "nptel", "mit ", "stanford", "harvard", "cs50",
        "khan academy", "freecodecamp", "gate", "upsc", "jee", "neet", "ncert", "cbse",
        "icse", "engineering", "mathematics", "math", "calculus", "algebra", "geometry",
        "physics", "chemistry", "biology", "economics", "accounting", "finance", "history",
        "geography", "programming", "coding", "python", "java", "c++", "c#", "javascript",
        "typescript", "react", "sql", "dbms", "dsa", "algorithm", "data structure",
        "operating system", "computer network", "machine learning", "deep learning",
        "study", "learn", "one shot", "marathon", "part 1", "part 2", "part 3"
    )

    private val youtubeEntertainmentKeywords = listOf(
        "#shorts", "shorts", "youtube music", "prank", "roast", "comedy", "funny", "meme",
        "trailer", "teaser", "vlog", "reaction", "gossip", "full movie", "movie", "web series",
        "music video", "lyrical", "official video", "song", "full song", "music", "lofi",
        "gameplay", "walkthrough", "gaming", "unboxing", "highlights", "ipl ", "bigg boss",
        "podcast", "celebrity", "reels", "standup", "stand-up",
        "cartoon", "cartoon network", "cartoonnetwork", "anime", "manga", "ben 10",
        "tom and jerry", "shinchan", "doraemon", "oggy", "motu patlu", "pogo",
        "hungama", "disney channel", "nickelodeon",
        "bgmi", "pubg", "valorant", "free fire", "minecraft", "fortnite", "gta v", "gta 5"
    )

    fun todayKey(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun getStateJson(context: Context): JSONObject {
        val p = prefs(context)
        val today = todayKey()
        val db = FocusDbHelper(context).readableDatabase
        var unlocks = 0
        db.rawQuery("SELECT count FROM unlock_days WHERE day = ?", arrayOf(today)).use { cur ->
            if (cur.moveToFirst()) unlocks = cur.getInt(0)
        }
        return JSONObject().apply {
            put("isActive", p.getBoolean("is_active", false))
            put("isPaused", p.getBoolean("is_paused", false))
            put("pausedRemainingSeconds", p.getInt("paused_remaining_sec", 0))
            put("endTimeMs", p.getLong("end_time_ms", 0L))
            put("totalSeconds", p.getInt("total_seconds", 45 * 60))
            put("selectedMinutes", p.getInt("selected_minutes", 45))
            put("blockSocial", p.getBoolean("block_social", true))
            put("blockAdult", p.getBoolean("block_adult", true))
            put("blockGambling", p.getBoolean("block_gambling", true))
            put("blockApps", p.getBoolean("block_apps", true))
            put("strictMode", p.getBoolean("strict_mode", false))
            put("isEmergencyBreak", p.getBoolean("is_emergency_break", false))
            put("emergencyBreakUsed", p.getBoolean("emergency_break_used", false))
            put("studyYouTubeOnly", p.getBoolean("study_yt_only", false))
            put("studyTopics", p.getString("study_topics", "") ?: "")
            put("selectedStudyFieldIndex", p.getInt("study_field_idx", 0))
            put("studyFields", p.getString("study_fields", "Computer Science & IT") ?: "Computer Science & IT")
            put("userName", p.getString("user_name", "") ?: "")
            put("onboardingDone", p.getBoolean("onboarding_done", false))
            put("accountCreated", p.getBoolean("account_created", false))
            put("accountEmail", p.getString("account_email", "") ?: "")
            put("pomodoroEnabled", p.getBoolean("pomodoro_enabled", false))
            put("pomodoroBreakMin", p.getInt("pomodoro_break_min", 5))
            put("isBreakPhase", p.getBoolean("is_break_phase", false))
            put("customDomains", p.getString("custom_domains", "") ?: "")
            put("customApps", p.getString("custom_apps", "") ?: "")
            put("blockedPackages", JSONArray(getBlockedPackages(context).sorted()))
            put("streakDays", p.getInt("streak_days", 0))
            put("bestStreak", p.getInt("best_streak", 0))
            put("completedCount", p.getInt("completed_count", 0))
            put("darkTheme", p.getBoolean("dark_theme", false))
            put("dailyLimitMinutes", p.getInt("daily_limit_minutes", 360))
            put("preloaderSound", p.getBoolean("preloader_sound", true))
            put("floatingBubble", p.getBoolean("floating_bubble", false))
            put("scheduleEnabled", p.getBoolean("schedule_enabled", false))
            put("scheduleStartHour", p.getInt("schedule_start_hour", 9))
            put("scheduleEndHour", p.getInt("schedule_end_hour", 17))
            put("unlockCount", unlocks)
            put("reminders", getActiveRemindersJson(context))
            put("schedules", getSchedulesJson(context))
            put("hasActiveSchedule", hasActiveScheduleNow(context))
        }
    }

    fun updateSettings(context: Context, map: Map<String, Any?>) {
        val e = prefs(context).edit()
        map.forEach { (k, v) ->
            when (v) {
                is Boolean -> e.putBoolean(k, v)
                is Int -> e.putInt(k, v)
                is Long -> e.putLong(k, v)
                is Number -> e.putInt(k, v.toInt())
                is String -> e.putString(k, v)
            }
        }
        e.apply()
        rebuildActiveDomains(context)
    }

    fun getBlockedPackages(context: Context): MutableSet<String> {
        val raw = prefs(context).getString("blocked_pkg_set", null)
        return if (raw == null) {
            defaultDistractingPackages.toMutableSet()
        } else {
            raw.split(',').map { it.trim() }.filter { it.isNotEmpty() }.toMutableSet()
        }
    }

    fun toggleBlockedPackage(context: Context, pkg: String, blocked: Boolean) {
        val set = getBlockedPackages(context)
        if (blocked) set.add(pkg) else set.remove(pkg)
        prefs(context).edit().putString("blocked_pkg_set", set.joinToString(",")).apply()
    }

    fun getManualBlockedPackages(context: Context): MutableSet<String> {
        val p = prefs(context)
        val raw = p.getString("manual_blocked_pkgs", "") ?: ""
        val set = raw.split(',').map { it.trim() }.filter { it.isNotEmpty() }.toMutableSet()
        val now = System.currentTimeMillis()
        val expired = set.filter { pkg ->
            val exp = p.getLong("manual_block_expiry_$pkg", 0L)
            exp > 0L && now >= exp
        }
        if (expired.isNotEmpty()) {
            val e = p.edit()
            val focusSet = getBlockedPackages(context)
            for (pkg in expired) {
                set.remove(pkg)
                focusSet.remove(pkg)
                e.remove("manual_block_expiry_$pkg")
            }
            e.putString("manual_blocked_pkgs", set.joinToString(","))
                .putString("blocked_pkg_set", focusSet.joinToString(","))
                .apply()
        }
        return set
    }

    fun getManualBlockRemainingMinutes(context: Context, pkg: String): Int {
        val exp = prefs(context).getLong("manual_block_expiry_$pkg", 0L)
        if (exp <= 0L) return 0
        val leftMs = (exp - System.currentTimeMillis()).coerceAtLeast(0L)
        return ((leftMs + 59_999L) / 60_000L).toInt()
    }

    fun toggleManualBlockedPackage(context: Context, pkg: String, blocked: Boolean, durationMinutes: Int = 0) {
        if (pkg.isBlank() || pkg == context.packageName || pkg == "com.android.settings") return
        val manual = getManualBlockedPackages(context)
        val focusSet = getBlockedPackages(context)
        val editor = prefs(context).edit()
        if (blocked) {
            manual.add(pkg)
            focusSet.add(pkg)
            if (durationMinutes > 0) {
                editor.putLong("manual_block_expiry_$pkg", System.currentTimeMillis() + durationMinutes * 60_000L)
            } else {
                editor.remove("manual_block_expiry_$pkg")
            }
        } else {
            // Strict lock: refuse early unblock while a timed manual block is still active!
            val leftMin = getManualBlockRemainingMinutes(context, pkg)
            if (leftMin > 0) {
                return
            }
            manual.remove(pkg)
            focusSet.remove(pkg)
            editor.remove("manual_block_expiry_$pkg")
        }
        editor
            .putString("manual_blocked_pkgs", manual.joinToString(","))
            .putString("blocked_pkg_set", focusSet.joinToString(","))
            .apply()
    }

    fun hasAnyActiveBlockRules(context: Context): Boolean {
        return isFocusCurrentlyBlocking(context) ||
            getManualBlockedPackages(context).isNotEmpty() ||
            hasActiveScheduleNow(context)
    }

    fun addSchedule(
        context: Context,
        label: String,
        startMinutes: Int,
        endMinutes: Int,
        daysMask: Int,
        packages: List<String>
    ): Long {
        val cleanLabel = label.trim().ifEmpty { "App Schedule" }
        val safePkgs = packages
            .map { it.trim() }
            .filter { it.isNotEmpty() && it != context.packageName && it != "com.android.settings" }
            .distinct()
        val db = FocusDbHelper(context).writableDatabase
        val cv = ContentValues().apply {
            put("label", cleanLabel)
            put("start_minutes", startMinutes.coerceIn(0, 1439))
            put("end_minutes", endMinutes.coerceIn(0, 1439))
            put("days_mask", if (daysMask <= 0) 127 else (daysMask and 127))
            put("packages", safePkgs.joinToString(","))
            put("enabled", 1)
        }
        return db.insert("schedules", null, cv)
    }

    fun isScheduleActiveById(context: Context, id: Long): Boolean {
        val cal = java.util.Calendar.getInstance()
        return getSchedules(context).any { it.id == id && isScheduleActiveAt(it, cal) }
    }

    fun setScheduleEnabled(context: Context, id: Long, enabled: Boolean): Boolean {
        if (!enabled && isScheduleActiveById(context, id)) {
            return false
        }
        val db = FocusDbHelper(context).writableDatabase
        db.execSQL("UPDATE schedules SET enabled = ? WHERE id = ?", arrayOf<Any>(if (enabled) 1 else 0, id))
        return true
    }

    fun deleteSchedule(context: Context, id: Long): Boolean {
        if (isScheduleActiveById(context, id)) {
            return false
        }
        val db = FocusDbHelper(context).writableDatabase
        db.delete("schedules", "id = ?", arrayOf(id.toString()))
        return true
    }

    fun getSchedules(context: Context): List<AppSchedule> {
        val db = FocusDbHelper(context).readableDatabase
        val list = ArrayList<AppSchedule>()
        db.rawQuery(
            "SELECT id, label, start_minutes, end_minutes, days_mask, packages, enabled FROM schedules ORDER BY start_minutes ASC, id ASC",
            null
        ).use { cur ->
            while (cur.moveToNext()) {
                val rawPkgs = cur.getString(5) ?: ""
                val pkgs = rawPkgs.split(',').map { it.trim() }.filter { it.isNotEmpty() }
                list.add(
                    AppSchedule(
                        id = cur.getLong(0),
                        label = cur.getString(1),
                        startMinutes = cur.getInt(2),
                        endMinutes = cur.getInt(3),
                        daysMask = cur.getInt(4),
                        packages = pkgs,
                        enabled = cur.getInt(6) == 1
                    )
                )
            }
        }
        return list
    }

    fun isScheduleActiveAt(s: AppSchedule, cal: java.util.Calendar = java.util.Calendar.getInstance()): Boolean {
        if (!s.enabled || s.packages.isEmpty()) return false
        val nowMin = cal.get(java.util.Calendar.HOUR_OF_DAY) * 60 + cal.get(java.util.Calendar.MINUTE)
        // Map Calendar.MONDAY=2..SUNDAY=1 to bit 0=Mon..bit 6=Sun
        fun dayBit(dayOfWeek: Int): Int = when (dayOfWeek) {
            java.util.Calendar.MONDAY -> 0
            java.util.Calendar.TUESDAY -> 1
            java.util.Calendar.WEDNESDAY -> 2
            java.util.Calendar.THURSDAY -> 3
            java.util.Calendar.FRIDAY -> 4
            java.util.Calendar.SATURDAY -> 5
            else -> 6
        }
        val todayBit = dayBit(cal.get(java.util.Calendar.DAY_OF_WEEK))
        val prevBit = (todayBit + 6) % 7
        return if (s.startMinutes <= s.endMinutes) {
            ((s.daysMask and (1 shl todayBit)) != 0) && nowMin in s.startMinutes until s.endMinutes
        } else {
            // Overnight schedule (e.g. 10:30 PM – 6:00 AM)
            (((s.daysMask and (1 shl todayBit)) != 0) && nowMin >= s.startMinutes) ||
                (((s.daysMask and (1 shl prevBit)) != 0) && nowMin < s.endMinutes)
        }
    }

    fun hasActiveScheduleNow(context: Context): Boolean {
        val cal = java.util.Calendar.getInstance()
        return getSchedules(context).any { isScheduleActiveAt(it, cal) }
    }

    private fun formatMinutes12h(totalMinutes: Int): String {
        val safe = totalMinutes.coerceIn(0, 1439)
        val h24 = safe / 60
        val m = safe % 60
        val ampm = if (h24 >= 12) "PM" else "AM"
        val h12 = if (h24 % 12 == 0) 12 else h24 % 12
        return String.format(Locale.US, "%d:%02d %s", h12, m, ampm)
    }

    fun getScheduleBlockReason(context: Context, pkg: String): String? {
        val cal = java.util.Calendar.getInstance()
        for (s in getSchedules(context)) {
            if (!isScheduleActiveAt(s, cal)) continue
            if (s.packages.any { it.equals(pkg, ignoreCase = true) }) {
                return "Blocked by \"${s.label}\" (${formatMinutes12h(s.startMinutes)} – ${formatMinutes12h(s.endMinutes)})"
            }
        }
        return null
    }

    fun getSchedulesJson(context: Context): JSONArray {
        val cal = java.util.Calendar.getInstance()
        val arr = JSONArray()
        for (s in getSchedules(context)) {
            arr.put(JSONObject().apply {
                put("id", s.id)
                put("label", s.label)
                put("startMinutes", s.startMinutes)
                put("endMinutes", s.endMinutes)
                put("daysMask", s.daysMask)
                put("packages", JSONArray(s.packages))
                put("enabled", s.enabled)
                put("activeNow", isScheduleActiveAt(s, cal))
            })
        }
        return arr
    }

    fun startFocusSession(
        context: Context,
        minutes: Int,
        blockSocial: Boolean,
        blockAdult: Boolean,
        blockGambling: Boolean,
        blockApps: Boolean,
        strictMode: Boolean,
        studyYouTubeOnly: Boolean,
        studyTopics: String,
        pomodoroEnabled: Boolean,
        pomodoroBreakMin: Int,
        customDomains: String,
        customApps: String
    ) {
        val clamped = minutes.coerceIn(1, 720)
        val totalSec = clamped * 60
        val endMs = System.currentTimeMillis() + totalSec * 1000L
        prefs(context).edit()
            .putBoolean("is_active", true)
            .putBoolean("is_paused", false)
            .putInt("paused_remaining_sec", 0)
            .putLong("end_time_ms", endMs)
            .putInt("total_seconds", totalSec)
            .putInt("selected_minutes", clamped)
            .putBoolean("block_social", blockSocial)
            .putBoolean("block_adult", blockAdult)
            .putBoolean("block_gambling", blockGambling)
            .putBoolean("block_apps", blockApps)
            .putBoolean("strict_mode", strictMode)
            .putBoolean("is_emergency_break", false)
            .putBoolean("emergency_break_used", false)
            .putInt("emergency_resume_remaining_sec", 0)
            .putBoolean("study_yt_only", studyYouTubeOnly)
            .putString("study_topics", studyTopics)
            .putBoolean("pomodoro_enabled", pomodoroEnabled)
            .putInt("pomodoro_break_min", pomodoroBreakMin.coerceIn(1, 60))
            .putBoolean("is_break_phase", false)
            .putBoolean("is_emergency_break", false)
            .putBoolean("emergency_break_used", false)
            .putInt("emergency_resume_remaining_sec", 0)
            .putString("custom_domains", customDomains)
            .putString("custom_apps", customApps)
            .apply()
        rebuildActiveDomains(context)
    }

    fun pauseFocusSession(context: Context): Int {
        val p = prefs(context)
        if (!p.getBoolean("is_active", false) || p.getBoolean("is_paused", false)) {
            return p.getInt("paused_remaining_sec", 0)
        }
        val remSec = ((p.getLong("end_time_ms", 0L) - System.currentTimeMillis()) / 1000L).toInt().coerceAtLeast(1)
        p.edit()
            .putBoolean("is_paused", true)
            .putInt("paused_remaining_sec", remSec)
            .apply()
        return remSec
    }

    fun resumeFocusSession(context: Context): Long {
        val p = prefs(context)
        if (!p.getBoolean("is_active", false)) return 0L
        val remSec = p.getInt("paused_remaining_sec", p.getInt("total_seconds", 45 * 60)).coerceAtLeast(1)
        val newEndMs = System.currentTimeMillis() + remSec * 1000L
        p.edit()
            .putBoolean("is_paused", false)
            .putInt("paused_remaining_sec", 0)
            .putLong("end_time_ms", newEndMs)
            .apply()
        return newEndMs
    }

    fun startEmergencyBreak(context: Context): Boolean {
        val p = prefs(context)
        if (!p.getBoolean("is_active", false) || !p.getBoolean("strict_mode", false)) return false
        if (p.getBoolean("is_emergency_break", false) || p.getBoolean("emergency_break_used", false)) return false
        val remSec = ((p.getLong("end_time_ms", 0L) - System.currentTimeMillis()) / 1000L).toInt().coerceAtLeast(1)
        p.edit()
            .putBoolean("is_emergency_break", true)
            .putBoolean("emergency_break_used", true)
            .putInt("emergency_resume_remaining_sec", remSec)
            .putBoolean("is_paused", false)
            .putLong("end_time_ms", System.currentTimeMillis() + 5 * 60_000L)
            .putInt("total_seconds", 5 * 60)
            .apply()
        return true
    }

    fun endEmergencyBreakAndResumeStrict(context: Context) {
        val p = prefs(context)
        val savedSec = p.getInt("emergency_resume_remaining_sec", 60).coerceAtLeast(1)
        p.edit()
            .putBoolean("is_emergency_break", false)
            .putInt("emergency_resume_remaining_sec", 0)
            .putLong("end_time_ms", System.currentTimeMillis() + savedSec * 1000L)
            .putInt("total_seconds", savedSec)
            .apply()
    }

    fun stopFocusSession(context: Context, completed: Boolean) {
        val p = prefs(context)
        val workedMin = p.getInt("selected_minutes", 45)
        val e = p.edit()
            .putBoolean("is_active", false)
            .putBoolean("is_paused", false)
            .putInt("paused_remaining_sec", 0)
            .putLong("end_time_ms", 0L)
            .putBoolean("is_break_phase", false)
            .putBoolean("is_emergency_break", false)
            .putBoolean("emergency_break_used", false)
            .putInt("emergency_resume_remaining_sec", 0)
        if (completed) {
            val today = todayKey()
            val lastDay = p.getString("last_streak_day", "") ?: ""
            var streak = p.getInt("streak_days", 0)
            if (lastDay != today) {
                streak += 1
                e.putString("last_streak_day", today)
            }
            val best = maxOf(p.getInt("best_streak", 0), streak)
            val count = p.getInt("completed_count", 0) + 1
            e.putInt("streak_days", streak)
                .putInt("best_streak", best)
                .putInt("completed_count", count)
            val db = FocusDbHelper(context).writableDatabase
            val cv = ContentValues().apply {
                put("started_at", System.currentTimeMillis())
                put("minutes", workedMin)
                put("completed", 1)
            }
            db.insert("focus_sessions", null, cv)
        }
        e.apply()
    }

    fun isFocusCurrentlyBlocking(context: Context): Boolean {
        val p = prefs(context)
        if (!p.getBoolean("is_active", false)) return false
        if (p.getBoolean("is_paused", false)) return false
        if (p.getBoolean("is_break_phase", false)) return false
        return p.getLong("end_time_ms", 0L) > System.currentTimeMillis()
    }

    fun incrementUnlock(context: Context) {
        val day = todayKey()
        val db = FocusDbHelper(context).writableDatabase
        db.execSQL(
            "INSERT INTO unlock_days(day, count) VALUES(?, 1) ON CONFLICT(day) DO UPDATE SET count = count + 1",
            arrayOf(day)
        )
    }

    fun recordSiteVisit(context: Context, domain: String, category: String, addSeconds: Int = 5) {
        val clean = domain.lowercase(Locale.US).removePrefix("www.").trim()
        if (clean.isEmpty() || !clean.contains('.')) return
        val day = todayKey()
        val p = prefs(context)
        val lastSite = p.getString("last_site_visit", "") ?: ""
        val lastSiteAt = p.getLong("last_site_visit_ms", 0L)
        val now = System.currentTimeMillis()
        // Increment site opens only when switching into a genuinely closed/new site (>3 min gap or first time)
        val countOpen = if (lastSite != clean && (now - lastSiteAt > 180_000L || lastSite.isEmpty())) 1 else 0
        p.edit().putString("last_site_visit", clean).putLong("last_site_visit_ms", now).apply()

        val db = FocusDbHelper(context).writableDatabase
        db.execSQL(
            "INSERT INTO site_visits(day, domain, category, seconds, visits) VALUES(?, ?, ?, ?, 1) " +
                "ON CONFLICT(day, domain) DO UPDATE SET seconds = seconds + ?, visits = visits + ?",
            arrayOf<Any>(day, clean, category, addSeconds, addSeconds, countOpen)
        )
    }

    fun addReminder(
        context: Context,
        title: String,
        eventAtMs: Long,
        preAlertMinutes: Int,
        repeatDaysMask: Int = 0
    ): Long {
        val cleanTitle = title.trim()
        if (cleanTitle.isEmpty()) return -1L
        val pre = preAlertMinutes.coerceIn(0, 120)
        val mask = repeatDaysMask and 127
        val db = FocusDbHelper(context).writableDatabase
        val cv = ContentValues().apply {
            put("title", cleanTitle)
            put("event_at_ms", eventAtMs)
            put("pre_alert_minutes", pre)
            put("pre_alert_sent", 0)
            put("due_alert_sent", 0)
            put("completed", 0)
            put("repeat_days_mask", mask)
        }
        val id = db.insert("reminders", null, cv)
        if (id > 0L) {
            scheduleReminderAlarms(context, id, eventAtMs, pre, preSent = false, dueSent = false)
        }
        return id
    }

    fun computeNextOccurrenceMs(baseEventAtMs: Long, repeatDaysMask: Int, afterMs: Long = System.currentTimeMillis()): Long? {
        val mask = repeatDaysMask and 127
        if (mask == 0) return null
        val src = java.util.Calendar.getInstance().apply { timeInMillis = baseEventAtMs }
        val hour = src.get(java.util.Calendar.HOUR_OF_DAY)
        val minute = src.get(java.util.Calendar.MINUTE)
        val cand = java.util.Calendar.getInstance().apply {
            timeInMillis = afterMs
            set(java.util.Calendar.HOUR_OF_DAY, hour)
            set(java.util.Calendar.MINUTE, minute)
            set(java.util.Calendar.SECOND, 0)
            set(java.util.Calendar.MILLISECOND, 0)
        }
        if (cand.timeInMillis <= afterMs + 1000L) {
            cand.add(java.util.Calendar.DAY_OF_YEAR, 1)
        }
        fun dayBit(dayOfWeek: Int): Int = when (dayOfWeek) {
            java.util.Calendar.MONDAY -> 0
            java.util.Calendar.TUESDAY -> 1
            java.util.Calendar.WEDNESDAY -> 2
            java.util.Calendar.THURSDAY -> 3
            java.util.Calendar.FRIDAY -> 4
            java.util.Calendar.SATURDAY -> 5
            else -> 6
        }
        for (i in 0..7) {
            val bit = dayBit(cand.get(java.util.Calendar.DAY_OF_WEEK))
            if ((mask and (1 shl bit)) != 0) {
                return cand.timeInMillis
            }
            cand.add(java.util.Calendar.DAY_OF_YEAR, 1)
        }
        return null
    }

    fun advanceRepeatingReminder(context: Context, item: EventReminder) {
        if (item.repeatDaysMask == 0) return
        val nextMs = computeNextOccurrenceMs(item.eventAtMs, item.repeatDaysMask, System.currentTimeMillis()) ?: return
        val db = FocusDbHelper(context).writableDatabase
        db.execSQL(
            "UPDATE reminders SET event_at_ms = ?, pre_alert_sent = 0, due_alert_sent = 0 WHERE id = ?",
            arrayOf<Any>(nextMs, item.id)
        )
        scheduleReminderAlarms(context, item.id, nextMs, item.preAlertMinutes, preSent = false, dueSent = false)
    }

    fun getReminderById(context: Context, id: Long): EventReminder? {
        val db = FocusDbHelper(context).readableDatabase
        db.rawQuery(
            "SELECT id, title, event_at_ms, pre_alert_minutes, pre_alert_sent, due_alert_sent, completed, repeat_days_mask FROM reminders WHERE id = ?",
            arrayOf(id.toString())
        ).use { cur ->
            if (!cur.moveToFirst()) return null
            return EventReminder(
                id = cur.getLong(0),
                title = cur.getString(1),
                eventAtMs = cur.getLong(2),
                preAlertMinutes = cur.getInt(3),
                preAlertSent = cur.getInt(4) == 1,
                dueAlertSent = cur.getInt(5) == 1,
                completed = cur.getInt(6) == 1,
                repeatDaysMask = cur.getInt(7)
            )
        }
    }

    fun getActiveReminders(context: Context): List<EventReminder> {
        val db = FocusDbHelper(context).readableDatabase
        val list = ArrayList<EventReminder>()
        db.rawQuery(
            "SELECT id, title, event_at_ms, pre_alert_minutes, pre_alert_sent, due_alert_sent, completed, repeat_days_mask FROM reminders WHERE completed = 0 ORDER BY event_at_ms ASC",
            null
        ).use { cur ->
            while (cur.moveToNext()) {
                list.add(
                    EventReminder(
                        id = cur.getLong(0),
                        title = cur.getString(1),
                        eventAtMs = cur.getLong(2),
                        preAlertMinutes = cur.getInt(3),
                        preAlertSent = cur.getInt(4) == 1,
                        dueAlertSent = cur.getInt(5) == 1,
                        completed = cur.getInt(6) == 1,
                        repeatDaysMask = cur.getInt(7)
                    )
                )
            }
        }
        return list
    }

    fun getActiveRemindersJson(context: Context): JSONArray {
        val arr = JSONArray()
        for (r in getActiveReminders(context)) {
            arr.put(JSONObject().apply {
                put("id", r.id)
                put("title", r.title)
                put("eventAtMs", r.eventAtMs)
                put("preAlertMinutes", r.preAlertMinutes)
                put("preAlertSent", r.preAlertSent)
                put("dueAlertSent", r.dueAlertSent)
                put("repeatDaysMask", r.repeatDaysMask)
            })
        }
        return arr
    }

    fun markReminderAlertSent(context: Context, id: Long, isPreAlert: Boolean) {
        val db = FocusDbHelper(context).writableDatabase
        val col = if (isPreAlert) "pre_alert_sent" else "due_alert_sent"
        db.execSQL("UPDATE reminders SET $col = 1 WHERE id = ?", arrayOf<Any>(id))
    }

    fun completeReminder(context: Context, id: Long) {
        cancelReminderAlarms(context, id)
        val db = FocusDbHelper(context).writableDatabase
        db.execSQL("UPDATE reminders SET completed = 1 WHERE id = ?", arrayOf<Any>(id))
    }

    fun deleteReminder(context: Context, id: Long) {
        cancelReminderAlarms(context, id)
        val db = FocusDbHelper(context).writableDatabase
        db.delete("reminders", "id = ?", arrayOf(id.toString()))
    }

    fun evaluateDueReminders(context: Context) {
        val now = System.currentTimeMillis()
        for (r in getActiveReminders(context)) {
            if (!r.preAlertSent && r.preAlertMinutes > 0) {
                val preMs = r.eventAtMs - r.preAlertMinutes * 60_000L
                if (now >= preMs && now < r.eventAtMs) {
                    ReminderReceiver().onReceive(
                        context,
                        Intent(context, ReminderReceiver::class.java).apply {
                            putExtra(ReminderReceiver.EXTRA_REMINDER_ID, r.id)
                            putExtra(ReminderReceiver.EXTRA_IS_PRE_ALERT, true)
                        }
                    )
                }
            }
            if (!r.dueAlertSent && now >= r.eventAtMs) {
                ReminderReceiver().onReceive(
                    context,
                    Intent(context, ReminderReceiver::class.java).apply {
                        putExtra(ReminderReceiver.EXTRA_REMINDER_ID, r.id)
                        putExtra(ReminderReceiver.EXTRA_IS_PRE_ALERT, false)
                    }
                )
            }
        }
    }

    fun rescheduleAllReminders(context: Context) {
        for (r in getActiveReminders(context)) {
            scheduleReminderAlarms(context, r.id, r.eventAtMs, r.preAlertMinutes, r.preAlertSent, r.dueAlertSent)
        }
    }

    private fun scheduleReminderAlarms(
        context: Context,
        id: Long,
        eventAtMs: Long,
        preAlertMinutes: Int,
        preSent: Boolean,
        dueSent: Boolean
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val now = System.currentTimeMillis()

        fun scheduleOne(triggerAtMs: Long, isPre: Boolean) {
            val reqCode = (id.toInt() * 10) + (if (isPre) 1 else 2)
            val intent = Intent(context, ReminderReceiver::class.java).apply {
                putExtra(ReminderReceiver.EXTRA_REMINDER_ID, id)
                putExtra(ReminderReceiver.EXTRA_IS_PRE_ALERT, isPre)
            }
            val pi = PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val fireAt = maxOf(now + 1000L, triggerAtMs)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || am.canScheduleExactAlarms()) {
                        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, fireAt, pi)
                    } else {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, fireAt, pi)
                    }
                } else {
                    am.set(AlarmManager.RTC_WAKEUP, fireAt, pi)
                }
            } catch (_: Exception) {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, fireAt, pi)
                    }
                } catch (_: Exception) {}
            }
        }

        if (!preSent && preAlertMinutes > 0) {
            val preAtMs = eventAtMs - preAlertMinutes * 60_000L
            if (eventAtMs > now) scheduleOne(preAtMs, true)
        }
        if (!dueSent && eventAtMs > now - 60_000L) {
            scheduleOne(eventAtMs, false)
        }
    }

    private fun cancelReminderAlarms(context: Context, id: Long) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (isPre in listOf(true, false)) {
            val reqCode = (id.toInt() * 10) + (if (isPre) 1 else 2)
            val intent = Intent(context, ReminderReceiver::class.java)
            val pi = PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )
            if (pi != null) {
                try { am.cancel(pi) } catch (_: Exception) {}
            }
        }
    }

    fun refreshRemoteBlocklists(context: Context): Boolean {
        var allOk = true
        for (cat in BlockCategory.values()) {
            try {
                val conn = (URL(cat.remoteUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 15000
                    readTimeout = 20000
                    setRequestProperty("User-Agent", "FocusGuard/1.1 Android")
                }
                if (conn.responseCode == 200) {
                    val out = File(context.filesDir, "blocklist_${cat.key}.txt")
                    val set = LinkedHashSet<String>()
                    BufferedReader(InputStreamReader(conn.inputStream)).use { br ->
                        br.forEachLine { line ->
                            val clean = line.substringBefore('#').trim()
                            if (clean.isNotEmpty()) {
                                val parts = clean.split(Regex("\\s+"))
                                val domain = if (parts.size >= 2) parts[1].lowercase(Locale.US) else parts[0].lowercase(Locale.US)
                                if (domain != "localhost" && domain != "0.0.0.0" && domain != "127.0.0.1" && domain.contains('.')) {
                                    set.add(domain)
                                }
                            }
                        }
                    }
                    out.writeText(set.joinToString("\n"))
                    cachedDomains[cat] = set
                } else {
                    allOk = false
                }
                conn.disconnect()
            } catch (_: Exception) {
                allOk = false
            }
        }
        rebuildActiveDomains(context)
        return allOk
    }

    fun rebuildActiveDomains(context: Context) {
        val p = prefs(context)
        val merged = HashSet<String>(4096)
        fun loadCategory(cat: BlockCategory, enabled: Boolean) {
            if (!enabled) return
            seedDomains[cat]?.let { merged.addAll(it) }
            val loaded = cachedDomains[cat] ?: run {
                val f = File(context.filesDir, "blocklist_${cat.key}.txt")
                if (f.exists()) {
                    f.readLines().map { it.trim().lowercase(Locale.US) }.filter { it.isNotEmpty() }.toSet()
                } else emptySet()
            }
            if (loaded.isNotEmpty()) {
                cachedDomains[cat] = loaded
                merged.addAll(loaded)
            }
        }
        loadCategory(BlockCategory.SOCIAL, p.getBoolean("block_social", true))
        loadCategory(BlockCategory.ADULT, p.getBoolean("block_adult", true))
        loadCategory(BlockCategory.GAMBLING, p.getBoolean("block_gambling", true))

        val customRaw = p.getString("custom_domains", "") ?: ""
        customRaw.split(',', '\n', ';', ' ')
            .map { it.trim().lowercase(Locale.US).removePrefix("https://").removePrefix("http://").removePrefix("www.").substringBefore('/') }
            .filter { it.contains('.') }
            .forEach { merged.add(it) }

        activeDomainSet = merged
    }

    fun isDomainBlocked(context: Context, host: String): Boolean {
        if (!isFocusCurrentlyBlocking(context)) return false
        if (activeDomainSet.isEmpty()) rebuildActiveDomains(context)
        var clean = host.lowercase(Locale.US).trimEnd('.')
        if (clean.isEmpty()) return false

        val domains = activeDomainSet
        while (clean.contains('.')) {
            if (domains.contains(clean)) return true
            val dot = clean.indexOf('.')
            if (dot < 0 || dot + 1 >= clean.length) break
            clean = clean.substring(dot + 1)
        }

        val customRaw = prefs(context).getString("custom_domains", "") ?: ""
        val kwList = customRaw.split(',', '\n', ';').map { it.trim().lowercase(Locale.US) }.filter { it.length >= 3 && !it.contains('.') }
        val hLow = host.lowercase(Locale.US)
        return kwList.any { hLow.contains(it) }
    }

    fun checkTextOrTitleViolation(context: Context, text: String, isYouTubePackage: Boolean = false): String? {
        if (!isFocusCurrentlyBlocking(context)) return null
        val t = text.trim()
        if (t.isEmpty()) return null
        val p = prefs(context)

        if (p.getBoolean("block_adult", true) && matchesCategoryKeyword(t, BlockCategory.ADULT)) {
            return "Safe & 18+ filter is active"
        }
        if (p.getBoolean("block_gambling", true) && matchesCategoryKeyword(t, BlockCategory.GAMBLING)) {
            return "Gambling site blocked during Focus Mode"
        }
        if (p.getBoolean("block_social", true) && matchesCategoryKeyword(t, BlockCategory.SOCIAL)) {
            return "Social media blocked during Focus Mode"
        }

        val customRaw = p.getString("custom_domains", "") ?: ""
        val customTerms = customRaw.split(',', '\n', ';').map { it.trim().lowercase(Locale.US) }.filter { it.length >= 3 }
        for (term in customTerms) {
            if (t.contains(term, ignoreCase = true)) {
                return "Blocked custom site ($term)"
            }
        }

        val studyYt = p.getBoolean("study_yt_only", false)
        if (studyYt && (isYouTubePackage || t.contains("youtube", ignoreCase = true))) {
            val blockedReason = checkStudyYouTubeViolation(context, t, isYouTubePackage)
            if (blockedReason != null) return blockedReason
        }
        return null
    }

    fun checkStudyYouTubeViolation(context: Context, title: String, insideYouTubeApp: Boolean): String? {
        val low = title.lowercase(Locale.US).trim()
        if (low.isEmpty()) return null

        // Always allow harmless launcher/search bars inside YouTube
        if (low == "youtube" || low == "search youtube" || low == "home" || low == "subscriptions" || low == "library" || low == "you") {
            return null
        }
        // Block Shorts & entertainment keywords unconditionally
        for (bad in youtubeEntertainmentKeywords) {
            if (containsWholeWord(low, bad) || (bad.length > 4 && low.contains(bad))) {
                return "Blocked by Study-Only YouTube ($bad)"
            }
        }
        // Check custom study topics + built-in study keywords
        val topicsRaw = prefs(context).getString("study_topics", "") ?: ""
        val userTopics = topicsRaw.split(',', '\n', ';').map { it.trim().lowercase(Locale.US) }.filter { it.isNotEmpty() }
        for (topic in userTopics) {
            if (containsWholeWord(low, topic)) return null
        }
        for (good in youtubeStudyKeywords) {
            if (containsWholeWord(low, good)) return null
        }
        // Inside native YouTube app, only act when text looks like a real video title (contains space and length >= 14) so navigation UI doesn't false-trigger
        if (insideYouTubeApp && (!low.contains(' ') || low.length < 14)) {
            return null
        }
        return "Only study topics are allowed on YouTube right now"
    }

    fun getPackageBlockReason(context: Context, pkg: String): String? {
        if (pkg.isBlank() || pkg == context.packageName || pkg == "com.android.settings" || pkg == "com.android.systemui") return null
        val lowPkg = pkg.lowercase(Locale.US)
        if (lowPkg.contains("launcher") || lowPkg == "com.bbk.launcher2" || lowPkg == "com.miui.home") return null

        // 1. Instant manual blocks from Dashboard Top Apps (enforced 24/7 even when Focus Mode is off!)
        val manualBlocked = getManualBlockedPackages(context)
        val matchedManual = manualBlocked.firstOrNull { it.equals(pkg, ignoreCase = true) }
        if (matchedManual != null) {
            val leftMin = getManualBlockRemainingMinutes(context, matchedManual)
            return if (leftMin > 0) {
                "Blocked for ${leftMin}m more"
            } else {
                "Blocked in Focus-Guard"
            }
        }

        // 2. Recurring app schedules (e.g. 8:30 AM – 5:00 PM)
        val scheduleReason = getScheduleBlockReason(context, pkg)
        if (scheduleReason != null) {
            return scheduleReason
        }

        // 3. Focus Mode rules (only active while Focus Mode is running and unpaused)
        if (!isFocusCurrentlyBlocking(context)) return null
        val p = prefs(context)
        if (p.getBoolean("block_social", true) && socialAppPackages.contains(lowPkg)) {
            return "Social media app blocked during Focus Mode"
        }
        if (p.getBoolean("block_apps", true)) {
            val blockedPkgs = getBlockedPackages(context)
            if (blockedPkgs.contains(pkg) || blockedPkgs.contains(lowPkg)) {
                return "Distracting app blocked during Focus Mode"
            }
            val customAppsRaw = p.getString("custom_apps", "") ?: ""
            val customAppTerms = customAppsRaw.split(',', '\n', ';').map { it.trim().lowercase(Locale.US) }.filter { it.length >= 3 }
            if (customAppTerms.any { lowPkg.contains(it) }) {
                return "Blocked app during Focus Mode"
            }
        }
        return null
    }

    private fun matchesCategoryKeyword(text: String, cat: BlockCategory): Boolean {
        val list = titleKeywords[cat] ?: return false
        for (kw in list) {
            if (kw.length <= 4) {
                if (containsWholeWord(text, kw)) return true
            } else if (text.contains(kw, ignoreCase = true)) {
                return true
            }
        }
        return false
    }

    fun containsWholeWord(text: String, phrase: String): Boolean {
        if (phrase.isBlank()) return false
        var start = 0
        while (start < text.length) {
            val idx = text.indexOf(phrase, start, ignoreCase = true)
            if (idx < 0) return false
            val leftOk = idx == 0 || !text[idx - 1].isLetterOrDigit()
            val rightIdx = idx + phrase.length
            val rightOk = rightIdx >= text.length || !text[rightIdx].isLetterOrDigit()
            if (leftOk && rightOk) return true
            start = idx + phrase.length
        }
        return false
    }
}
