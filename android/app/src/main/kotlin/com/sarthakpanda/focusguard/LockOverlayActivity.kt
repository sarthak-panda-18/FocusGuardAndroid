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
                countdownView?.text = "Blocked in Focus-Guard"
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
        val target = intent.getStringExtra("blocked_target") ?: "This app"
        val reason = intent.getStringExtra("blocked_reason") ?: "Paused to protect your focus"

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(64, 64, 64, 64)
            setBackgroundColor(Color.parseColor("#0E0A08"))
        }

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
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
            setPadding(0, 0, 0, 18)
        }

        val timer = TextView(this).apply {
            text = ""
            textSize = 12.5f
            setTypeface(null, Typeface.BOLD)
            setTextColor(Color.parseColor("#FF9B42"))
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 32)
        }
        countdownView = timer

        val btn = Button(this).apply {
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
            setOnClickListener { goToHomeLauncher() }
        }

        card.addView(brand)
        card.addView(title)
        card.addView(subtitle)
        card.addView(detail)
        card.addView(timer)
        card.addView(btn, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ))

        root.addView(card, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ))

        setContentView(root)
        updateCountdown()
    }
}
