package com.sarthakpanda.focusguard

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.window.OnBackInvokedDispatcher

class LockOverlayActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private var countdownView: TextView? = null

    private val countdownRunnable = object : Runnable {
        override fun run() {
            updateCountdown()
            handler.postDelayed(this, 1000L)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) {
                goToHomeLauncher()
            }
        }
        renderContent(intent)
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        if (intent != null) renderContent(intent)
    }

    override fun onResume() {
        super.onResume()
        handler.removeCallbacks(countdownRunnable)
        handler.post(countdownRunnable)
    }

    override fun onPause() {
        handler.removeCallbacks(countdownRunnable)
        super.onPause()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // Strict lock: never drop back into the blocked app underneath!
        goToHomeLauncher()
    }

    private fun goToHomeLauncher() {
        val home = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_HOME)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
        }
        startActivity(home)
        finish()
    }

    private fun updateCountdown() {
        val prefs = BlocklistStore.prefs(this)
        val isFocusOn = prefs.getBoolean("is_active", false) && !prefs.getBoolean("is_paused", false)
        if (!isFocusOn) {
            if (BlocklistStore.hasActiveScheduleNow(this)) {
                countdownView?.text = "Blocked by schedule"
                return
            }
            if (BlocklistStore.getManualBlockedPackages(this).isNotEmpty()) {
                countdownView?.text = "Manually blocked"
                return
            }
            finish()
            return
        }
        val remainMs = (prefs.getLong("end_time_ms", 0L) - System.currentTimeMillis()).coerceAtLeast(0L)
        val mins = (remainMs / 60000L).toInt()
        val secs = ((remainMs % 60000L) / 1000L).toInt()
        countdownView?.text = String.format("%02d:%02d remaining", mins, secs)
        if (remainMs <= 0L && !BlocklistStore.hasAnyActiveBlockRules(this)) {
            finish()
        }
    }

    private fun renderContent(intent: Intent) {
        val target = intent.getStringExtra("blocked_target") ?: "Distraction"
        val reason = intent.getStringExtra("blocked_reason") ?: "Blocked during Focus Mode"

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(68, 72, 68, 72)
            setBackgroundColor(Color.parseColor("#0F1612"))
        }

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(56, 60, 56, 56)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#16201A"))
                setStroke(2, Color.parseColor("#2D3F34"))
                cornerRadius = 44f
            }
        }

        val badge = TextView(this).apply {
            text = "FOCUS SHIELD ACTIVE"
            textSize = 11.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#34D399"))
            setPadding(36, 14, 36, 14)
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#1E2B23"))
                setStroke(2, Color.parseColor("#2D4F3B"))
                cornerRadius = 999f
            }
        }

        val title = TextView(this).apply {
            text = "You cannot open this App right now"
            textSize = 23f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#F2EFE9"))
            gravity = Gravity.CENTER
            setPadding(0, 34, 0, 12)
        }

        val subtitle = TextView(this).apply {
            text = "Make sure that you're focused Lad !!"
            textSize = 16.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#34D399"))
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 18)
        }

        val detail = TextView(this).apply {
            text = "$target\n$reason"
            textSize = 14.5f
            setTextColor(Color.parseColor("#9BB0A2"))
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 26)
        }

        val countdown = TextView(this).apply {
            textSize = 20f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#F2EFE9"))
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 38)
        }.also { countdownView = it }

        val backBtn = Button(this).apply {
            text = "Go to Home"
            textSize = 15.5f
            isAllCaps = false
            setTextColor(Color.WHITE)
            setPadding(56, 30, 56, 30)
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.parseColor("#166534"), Color.parseColor("#0F3D22"))
            ).apply {
                cornerRadius = 32f
            }
            setOnClickListener {
                goToHomeLauncher()
            }
        }

        card.addView(badge, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        card.addView(title)
        card.addView(subtitle)
        card.addView(detail)
        card.addView(countdown)
        card.addView(backBtn, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))

        root.addView(card, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
        setContentView(root)
        updateCountdown()
    }
}
