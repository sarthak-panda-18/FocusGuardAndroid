package com.sarthakpanda.focusguard

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

class FocusGuardAccessibilityService : AccessibilityService() {
    companion object {
        @Volatile
        var isConnected: Boolean = false

        private val browserPackages = setOf(
            "com.android.chrome",
            "com.chrome.beta",
            "com.chrome.dev",
            "com.microsoft.emmx",
            "com.brave.browser",
            "org.mozilla.firefox",
            "com.sec.android.app.sbrowser",
            "com.opera.browser",
            "com.opera.mini.native",
            "com.vivaldi.browser",
            "com.duckduckgo.mobile.android"
        )

        private val youtubePackages = setOf(
            "com.google.android.youtube",
            "app.revanced.android.youtube",
            "com.google.android.apps.youtube.kids"
        )
    }

    private val handler = Handler(Looper.getMainLooper())
    private var lastTriggerMs = 0L

    override fun onServiceConnected() {
        super.onServiceConnected()
        isConnected = true
    }

    override fun onUnbind(intent: Intent?): Boolean {
        isConnected = false
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        isConnected = false
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val ev = event ?: return
        val pkg = ev.packageName?.toString() ?: rootInActiveWindow?.packageName?.toString() ?: return
        if (pkg == packageName) return
        if (!BlocklistStore.hasAnyActiveBlockRules(applicationContext)) return

        val now = System.currentTimeMillis()
        if (now - lastTriggerMs < 900L) return

        // 1. Strict package blocking (Social apps + Distracting apps + Custom apps)
        val pkgReason = BlocklistStore.getPackageBlockReason(applicationContext, pkg)
        if (pkgReason != null) {
            val appLabel = try {
                packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
            } catch (_: Exception) { pkg }
            triggerBlock(appLabel, pkgReason, goHome = true)
            return
        }

        // Fallback: also inspect root active window package in case Android fired SystemUI transition event
        val activePkg = rootInActiveWindow?.packageName?.toString()
        if (!activePkg.isNullOrEmpty() && activePkg != packageName && activePkg != pkg) {
            val activeReason = BlocklistStore.getPackageBlockReason(applicationContext, activePkg)
            if (activeReason != null) {
                val appLabel = try {
                    packageManager.getApplicationLabel(packageManager.getApplicationInfo(activePkg, 0)).toString()
                } catch (_: Exception) { activePkg }
                triggerBlock(appLabel, activeReason, goHome = true)
                return
            }
        }

        // Remaining YouTube / Browser keyword rules apply only during active Focus Mode
        if (!BlocklistStore.isFocusCurrentlyBlocking(applicationContext)) return
        val prefs = BlocklistStore.prefs(applicationContext)

        // 2. Check YouTube App when Study-Only YouTube is enabled
        if (youtubePackages.contains(pkg) && prefs.getBoolean("study_yt_only", false)) {
            val root = rootInActiveWindow ?: return
            val inspection = inspectYouTubeTree(root)
            if (inspection.isShortsActive) {
                triggerBlock("YouTube Shorts", "YouTube Shorts blocked by Study-Only mode", goHome = false)
                return
            }
            for (candidate in inspection.titles) {
                val reason = BlocklistStore.checkStudyYouTubeViolation(applicationContext, candidate, insideYouTubeApp = true)
                if (reason != null) {
                    triggerBlock("YouTube", reason, goHome = false)
                    return
                }
            }
            return
        }

        // 3. Check Browsers (URL bar & page text/titles)
        if (browserPackages.contains(pkg)) {
            val root = rootInActiveWindow ?: return
            val texts = collectTexts(root, maxNodes = 45)
            for (t in texts) {
                if (t.contains('.') && !t.contains(' ') && t.length in 4..80) {
                    val host = t.lowercase().removePrefix("https://").removePrefix("http://").removePrefix("www.").substringBefore('/')
                    if (host.contains('.') && BlocklistStore.isDomainBlocked(applicationContext, host)) {
                        triggerBlock(host, "Website blocked during Focus Mode", goHome = false)
                        return
                    }
                }
                val reason = BlocklistStore.checkTextOrTitleViolation(applicationContext, t, isYouTubePackage = false)
                if (reason != null) {
                    triggerBlock("Browser", reason, goHome = false)
                    return
                }
            }
        }
    }

    private data class YouTubeInspectResult(val isShortsActive: Boolean, val titles: List<String>)

    private fun inspectYouTubeTree(root: AccessibilityNodeInfo): YouTubeInspectResult {
        var shortsActive = false
        val titles = ArrayList<String>()
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        var visited = 0
        while (queue.isNotEmpty() && visited < 55) {
            val node = queue.removeFirst()
            visited++
            val viewId = node.viewIdResourceName ?: ""
            if (viewId.contains("reel_recycler") || viewId.contains("reel_player") || viewId.contains("shorts_player")) {
                shortsActive = true
                break
            }
            val txt = node.text?.toString()?.trim()
            if (!txt.isNullOrEmpty() && txt.length >= 6) {
                if (viewId.contains("title") || viewId.contains("video_info") || txt.contains('#')) {
                    titles.add(txt)
                }
            }
            val desc = node.contentDescription?.toString()?.trim()
            if (!desc.isNullOrEmpty() && desc.contains("#shorts", ignoreCase = true)) {
                shortsActive = true
                break
            }
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }
        }
        return YouTubeInspectResult(shortsActive, titles)
    }

    private fun collectTexts(root: AccessibilityNodeInfo, maxNodes: Int): List<String> {
        val out = ArrayList<String>()
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        var count = 0
        while (queue.isNotEmpty() && count < maxNodes) {
            val node = queue.removeFirst()
            count++
            node.text?.toString()?.trim()?.takeIf { it.length >= 3 }?.let { out.add(it) }
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }
        }
        return out
    }

    private fun triggerBlock(target: String, reason: String, goHome: Boolean) {
        lastTriggerMs = System.currentTimeMillis()
        handler.post {
            // Show the Focus Shield popup directly first instead of closing the app immediately;
            // the user taps "Go to Home" on the popup to leave the blocked app.
            val i = Intent(applicationContext, LockOverlayActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_NO_HISTORY
                )
                putExtra("blocked_target", target)
                putExtra("blocked_reason", reason)
            }
            try { startActivity(i) } catch (_: Exception) {}
        }
    }

    override fun onInterrupt() {
        isConnected = false
    }
}
