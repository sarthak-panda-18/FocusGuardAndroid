import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/ember_theme.dart';

class DashboardScreen extends StatefulWidget {
  final EmberPalette palette;
  final Map<String, dynamic> summary;
  final Map<String, dynamic> appState;
  final List<Map<String, dynamic>> reminders;
  final int selectedDayOffset;
  final String? selectedDateKey;
  final ValueChanged<int> onSelectDay;
  final ValueChanged<String?> onSelectDateKey;
  final ValueChanged<List<Map<String, dynamic>>> onRemindersChanged;
  final VoidCallback onRefresh;
  final VoidCallback? onOpenFocus;
  final VoidCallback? onOpenSchedules;

  const DashboardScreen({
    super.key,
    required this.palette,
    required this.summary,
    required this.appState,
    required this.reminders,
    required this.selectedDayOffset,
    required this.selectedDateKey,
    required this.onSelectDay,
    required this.onSelectDateKey,
    required this.onRemindersChanged,
    required this.onRefresh,
    this.onOpenFocus,
    this.onOpenSchedules,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with AutomaticKeepAliveClientMixin {
  final Map<String, Uint8List> _iconCache = {};
  final TextEditingController _remTitleCtrl = TextEditingController();
  late TimeOfDay _remTime;
  int _remDayOffset = 0; // 0 = Today, 1 = Tomorrow
  int _remPreMin = 5;
  String _remError = '';
  Timer? _countdownTimer;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final nextSlot = DateTime.now().add(const Duration(minutes: 30));
    _remDayOffset = nextSlot.day != DateTime.now().day ? 1 : 0;
    _remTime = TimeOfDay(hour: nextSlot.hour, minute: (nextSlot.minute ~/ 5) * 5);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.reminders.isNotEmpty) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _remTitleCtrl.dispose();
    super.dispose();
  }

  Uint8List? _decodeIcon(String pkg, String b64) {
    if (b64.isEmpty) return null;
    return _iconCache.putIfAbsent(pkg, () => base64Decode(b64));
  }

  String _greetingText() {
    final hr = DateTime.now().hour;
    final prefix = hr < 12
        ? 'Good Morning'
        : hr < 17
            ? 'Good Afternoon'
            : 'Good Evening';
    final name = (widget.appState['userName'] ?? '').toString().trim();
    return name.isEmpty ? prefix : '$prefix, $name';
  }

  String _formatLimit(int totalMinutes) {
    final h = totalMinutes ~/ 60;
    final m = totalMinutes % 60;
    if (h > 0 && m > 0) return '${h}h ${m}m';
    if (h > 0) return '${h}h';
    return '${m}m';
  }

  Future<void> _openDailyLimitSheet(int currentMinutes) async {
    final p = widget.palette;
    int draft = currentMinutes.clamp(30, 720);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(color: p.border, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Daily screen time limit',
                      style: TextStyle(color: p.text, fontSize: 19, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Set how much time you want to allow yourself on your phone each day.',
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 18),
                    Center(
                      child: Text(
                        _formatLimit(draft),
                        style: TextStyle(color: p.accent, fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -0.6),
                      ),
                    ),
                    Slider(
                      value: draft.toDouble(),
                      min: 30,
                      max: 720,
                      divisions: 46, // 15-minute steps
                      activeColor: p.accent,
                      inactiveColor: p.subtle,
                      onChanged: (v) => setSheetState(() => draft = ((v / 15).round() * 15).clamp(30, 720)),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [60, 120, 180, 240, 300, 360, 480, 600].map((mins) {
                        final sel = draft == mins;
                        return ChoiceChip(
                          label: Text(
                            _formatLimit(mins),
                            style: TextStyle(
                              color: sel ? Colors.white : p.text,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                          ),
                          selected: sel,
                          selectedColor: p.accent,
                          backgroundColor: p.surface2,
                          side: BorderSide(color: sel ? p.accent : p.border),
                          showCheckmark: false,
                          onSelected: (_) => setSheetState(() => draft = mins),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: p.isDark ? const Color(0xFFEFE5D8) : const Color(0xFF30241D),
                          foregroundColor: p.isDark ? const Color(0xFF261C16) : Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                        ),
                        onPressed: () async {
                          await NativeBridge.updateSettings({'daily_limit_minutes': draft});
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          widget.onRefresh();
                        },
                        child: const Text('Save daily limit', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    DateTime initial = now;
    if (widget.selectedDateKey != null && widget.selectedDateKey!.length == 10) {
      initial = DateTime.tryParse(widget.selectedDateKey!) ?? now;
    } else if (widget.selectedDayOffset < 6) {
      initial = now.subtract(Duration(days: 6 - widget.selectedDayOffset));
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: now.subtract(const Duration(days: 90)),
      lastDate: now,
    );
    if (picked == null || !mounted) return;
    final key = '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    widget.onSelectDateKey(key);
  }

  Future<void> _pickReminderTime() async {
    final picked = await showTimePicker(context: context, initialTime: _remTime);
    if (picked != null && mounted) {
      setState(() {
        _remTime = picked;
        _remError = '';
      });
    }
  }

  Future<void> _submitReminder() async {
    final title = _remTitleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _remError = 'Enter a task or event name first.');
      return;
    }
    final now = DateTime.now();
    final baseDay = DateTime(now.year, now.month, now.day).add(Duration(days: _remDayOffset));
    final eventDt = DateTime(baseDay.year, baseDay.month, baseDay.day, _remTime.hour, _remTime.minute);
    if (eventDt.isBefore(now.subtract(const Duration(seconds: 5)))) {
      setState(() => _remError = _remDayOffset == 0
          ? 'Pick a future time today, or switch to Tomorrow.'
          : 'Pick a future time.');
      return;
    }

    final updated = await NativeBridge.addReminder(
      title: title,
      eventAtMs: eventDt.millisecondsSinceEpoch,
      preAlertMinutes: _remPreMin,
    );
    if (!mounted) return;
    _remTitleCtrl.clear();
    setState(() => _remError = '');
    widget.onRemindersChanged(updated);
  }

  String _formatReminderCountdown(int eventAtMs, bool preSent, bool dueSent) {
    final diffMs = eventAtMs - DateTime.now().millisecondsSinceEpoch;
    if (diffMs <= 0) {
      final agoMin = (-diffMs) ~/ 60000;
      if (agoMin < 1) return dueSent ? 'Triggered' : 'Due now';
      return '${agoMin}m ago';
    }
    final totalSec = (diffMs / 1000).ceil();
    if (totalSec < 60) return 'in ${totalSec}s';
    final totalMin = totalSec ~/ 60;
    final remSec = totalSec % 60;
    if (totalMin < 60) return 'in ${totalMin}m ${remSec.toString().padLeft(2, '0')}s';
    final hrs = totalMin ~/ 60;
    final mins = totalMin % 60;
    return 'in ${hrs}h ${mins.toString().padLeft(2, '0')}m';
  }

  String _formatClockTime(int eventAtMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(eventAtMs);
    final hr12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final now = DateTime.now();
    final dayLabel = (dt.year == now.year && dt.month == now.month && dt.day == now.day)
        ? 'Today'
        : 'Tomorrow';
    return '$dayLabel · $hr12:$min $ampm';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = widget.palette;
    final hasPerm = widget.summary['hasUsagePermission'] == true;
    final selectedSec = (widget.summary['selectedTotalSeconds'] as num?)?.toInt() ?? 0;
    final unlocks = (widget.summary['unlockCount'] as num?)?.toInt() ?? (widget.appState['unlockCount'] as num?)?.toInt() ?? 0;
    final workDevPct = (widget.summary['workDevPercent'] as num?)?.toInt() ?? 0;
    final isCustomPast = widget.summary['isCustomPastDate'] == true;
    final isTodaySummary = widget.summary['isToday'] == true;
    final selectedDateKey = (widget.summary['selectedDateKey'] ?? '').toString();

    final dailyLabels = List<String>.from((widget.summary['dailyLabels'] as List?) ?? ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']);
    final dailySeconds = ((widget.summary['dailySeconds'] as List?) ?? List.filled(7, 0)).map((e) => (e as num).toInt()).toList();
    final hourlySeconds = ((widget.summary['hourlySeconds'] as List?) ?? List.filled(24, 0)).map((e) => (e as num).toInt()).toList();
    final topApps = ((widget.summary['topApps'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    final maxAppSec = topApps.isNotEmpty ? ((topApps.first['seconds'] as num?)?.toInt() ?? 1).clamp(1, 1 << 30) : 1;
    final totalAppOpens = topApps.fold<int>(0, (sum, a) => sum + ((a['opens'] as num?)?.toInt() ?? 1));
    final streakDays = (widget.appState['streakDays'] as num?)?.toInt() ?? 0;
    final dailyLimitMinutes = ((widget.appState['dailyLimitMinutes'] as num?)?.toInt() ?? 360).clamp(30, 720);
    final dailyLimitSeconds = dailyLimitMinutes * 60;
    final limitProgress = (selectedSec / dailyLimitSeconds).clamp(0.0, 1.0);
    final remainingSec = dailyLimitSeconds - selectedSec;
    final limitLabel = _formatLimit(dailyLimitMinutes);
    final schedulesList = ((widget.appState['schedules'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final activeSchedule = schedulesList.where((s) => s['activeNow'] == true).firstOrNull;
    final String pillLabel = activeSchedule != null
        ? '${(activeSchedule['label'] ?? 'Schedule').toString()} · active now'
        : (widget.appState['isActive'] == true ? 'Focus session active' : 'Start focus session');

    final dayTitle = isTodaySummary
        ? 'of $limitLabel daily limit'
        : isCustomPast && selectedDateKey.isNotEmpty
            ? 'on $selectedDateKey'
            : (widget.selectedDayOffset == 6 ? 'of $limitLabel daily limit' : 'on ${dailyLabels[widget.selectedDayOffset]}');

    return RefreshIndicator(
      color: p.accent,
      backgroundColor: p.surface,
      onRefresh: () async => widget.onRefresh(),
      child: EmberResponsiveFrame(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 114),
          children: [
            // Soft Greeting + Bold "Stay locked in" (matches reference UI)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _greetingText(),
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Stay locked in',
                          style: TextStyle(
                            color: p.text,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Pick date',
                    onPressed: _pickCustomDate,
                    icon: Icon(
                      Icons.calendar_today_rounded,
                      size: 19,
                      color: isCustomPast ? p.accent : p.muted,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: widget.onRefresh,
                    icon: Icon(Icons.refresh_rounded, size: 22, color: p.muted),
                  ),
                ],
              ),
            ),

            if (widget.selectedDateKey != null) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: Icon(Icons.close_rounded, size: 15, color: p.accent),
                    backgroundColor: p.surface,
                    side: BorderSide(color: p.border),
                    label: Text('Viewing $selectedDateKey · Back to Today', style: TextStyle(color: p.text, fontSize: 12, fontWeight: FontWeight.w600)),
                    onPressed: () => widget.onSelectDateKey(null),
                  ),
                ),
              ),
            ],

            if (!hasPerm) ...[
              EmberCard(
                p: p,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.shield_outlined, color: p.warning, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Usage Access Needed',
                          style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Grant Android Usage Access so Focus-Guard can display accurate app screen time and 7-day trends.',
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    EmberHeroButton(
                      p: p,
                      height: 42,
                      label: 'Grant Usage Access',
                      icon: Icons.lock_open_rounded,
                      onPressed: () async {
                        await NativeBridge.requestPermission('usageStats');
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Hero Daily Limit Ring Card (responsive size + smooth animated progress ring!)
            EmberEntrance(
              delayMs: 0,
              child: SmoothTapScale(
                pressedScale: 0.985,
                onTap: () => _openDailyLimitSheet(dailyLimitMinutes),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.lerp(p.surface, Colors.white, p.isDark ? 0.03 : 0.4) ?? p.surface,
                        p.surface,
                        Color.lerp(p.surface, p.surface2, p.isDark ? 0.35 : 0.22) ?? p.surface,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: p.border.withValues(alpha: p.isDark ? 0.92 : 0.72)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: p.isDark ? 0.28 : 0.048),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                      BoxShadow(
                        color: p.accent.withValues(alpha: p.isDark ? 0.08 : 0.035),
                        blurRadius: 30,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                child: Column(
                  children: [
                    LayoutBuilder(
                      builder: (context, cons) {
                        final ringSize = (cons.maxWidth * 0.56).clamp(150.0, 194.0);
                        return SizedBox(
                          width: ringSize,
                          height: ringSize,
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 0, end: limitProgress),
                            duration: const Duration(milliseconds: 650),
                            curve: Curves.easeOutCubic,
                            builder: (_, animatedProgress, child) {
                              return CustomPaint(
                                painter: _DailyLimitRingPainter(
                                  progress: animatedProgress,
                                  trackColor: p.subtle,
                                  ringColor: remainingSec < 0 ? p.warning : p.accent,
                                ),
                                child: child,
                              );
                            },
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    formatDuration(selectedSec),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: p.text,
                                      fontSize: ringSize < 165 ? 22 : 25,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.5,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                  if (isTodaySummary) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'Today screen time',
                                      style: TextStyle(
                                        color: p.muted,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          dayTitle,
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Icons.edit_outlined, size: 14, color: p.muted.withValues(alpha: 0.75)),
                      ],
                    ),
                    if (isTodaySummary) ...[
                      const SizedBox(height: 4),
                      Text(
                        remainingSec >= 0
                            ? '${_formatLimit(remainingSec ~/ 60)} left today'
                            : '${_formatLimit((-remainingSec) ~/ 60)} over limit',
                        style: TextStyle(
                          color: remainingSec >= 0 ? p.success : p.warning,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            ),
            const SizedBox(height: 14),

            // 2 Clean Minimal Metric Tiles (matching reference: big bold stat + muted label)
            EmberEntrance(
              delayMs: 60,
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(p.surface, Colors.white, p.isDark ? 0.025 : 0.35) ?? p.surface,
                            Color.lerp(p.surface, p.surface2, p.isDark ? 0.32 : 0.18) ?? p.surface,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: p.border.withValues(alpha: p.isDark ? 0.9 : 0.68)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: p.isDark ? 0.22 : 0.036),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$unlocks',
                            style: TextStyle(
                              color: p.text,
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Phone\nunlocks',
                            style: TextStyle(color: p.muted, fontSize: 14, height: 1.25),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(p.surface, Colors.white, p.isDark ? 0.025 : 0.35) ?? p.surface,
                            Color.lerp(p.surface, p.surface2, p.isDark ? 0.32 : 0.18) ?? p.surface,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: p.border.withValues(alpha: p.isDark ? 0.9 : 0.68)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: p.isDark ? 0.22 : 0.036),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${streakDays}d',
                            style: TextStyle(
                              color: p.text,
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Streak\n$workDevPct% work',
                            style: TextStyle(color: p.muted, fontSize: 14, height: 1.25),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Full-width Espresso Pill CTA (matching "Study lock 6-9 PM" pill)
            EmberEntrance(
              delayMs: 110,
              child: SmoothTapScale(
                pressedScale: 0.97,
                onTap: activeSchedule != null ? widget.onOpenSchedules : widget.onOpenFocus,
                child: Container(
                  width: double.infinity,
                  height: 54,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: p.isDark
                          ? const [Color(0xFFF6ECE0), Color(0xFFE7DACA)]
                          : const [Color(0xFF3E3027), Color(0xFF2B2019)],
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: p.isDark ? 0.3 : 0.16),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      pillLabel,
                      style: TextStyle(
                        color: p.isDark ? const Color(0xFF261C16) : Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),

            // Scheduled Event Reminders Card (Works even when minimized!)
            EmberCard(
              p: p,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.notifications_active_outlined, color: p.accent, size: 19),
                          const SizedBox(width: 8),
                          Text('Event reminders', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16)),
                        ],
                      ),
                      Text(
                        widget.reminders.isEmpty
                            ? '5m before + on-time'
                            : '${widget.reminders.length} scheduled',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _remTitleCtrl,
                    style: TextStyle(color: p.text, fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'What do you need to work on? (e.g. DSA prep)',
                      hintStyle: TextStyle(color: p.muted.withValues(alpha: 0.65), fontSize: 13),
                      filled: true,
                      fillColor: p.surface2,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                    ),
                    onChanged: (_) {
                      if (_remError.isNotEmpty) setState(() => _remError = '');
                    },
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ChoiceChip(
                        label: Text(_remDayOffset == 0 ? 'Today' : 'Tomorrow', style: TextStyle(color: p.text, fontSize: 12.5, fontWeight: FontWeight.w600)),
                        selected: true,
                        selectedColor: p.subtle,
                        side: BorderSide(color: p.border),
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _remDayOffset = _remDayOffset == 0 ? 1 : 0),
                      ),
                      ActionChip(
                        avatar: Icon(Icons.schedule_rounded, size: 15, color: p.accent),
                        backgroundColor: p.surface2,
                        side: BorderSide(color: p.border),
                        label: Text(
                          _remTime.format(context),
                          style: TextStyle(color: p.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        onPressed: _pickReminderTime,
                      ),
                      DropdownButtonHideUnderline(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.border),
                          ),
                          child: DropdownButton<int>(
                            value: _remPreMin,
                            isDense: true,
                            dropdownColor: p.surface2,
                            style: TextStyle(color: p.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                            items: const [
                              DropdownMenuItem(value: 5, child: Text('5m before')),
                              DropdownMenuItem(value: 10, child: Text('10m before')),
                              DropdownMenuItem(value: 15, child: Text('15m before')),
                              DropdownMenuItem(value: 30, child: Text('30m before')),
                              DropdownMenuItem(value: 0, child: Text('At time only')),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _remPreMin = v);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_remError.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(_remError, style: TextStyle(color: p.warning, fontSize: 12)),
                  ],
                  const SizedBox(height: 10),
                  EmberHeroButton(
                    p: p,
                    height: 40,
                    label: 'Add reminder',
                    icon: Icons.add_alarm_rounded,
                    onPressed: _submitReminder,
                  ),
                  if (widget.reminders.isEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      'No upcoming reminders yet. Add a time above to get a 5-minute heads-up and on-time alert — even while minimized.',
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    ...widget.reminders.map((r) {
                      final id = (r['id'] as num).toInt();
                      final title = (r['title'] ?? '').toString();
                      final eventAtMs = (r['eventAtMs'] as num).toInt();
                      final preMin = (r['preAlertMinutes'] as num?)?.toInt() ?? 5;
                      final preSent = r['preAlertSent'] == true;
                      final dueSent = r['dueAlertSent'] == true;
                      final cd = _formatReminderCountdown(eventAtMs, preSent, dueSent);
                      final sub = '${_formatClockTime(eventAtMs)}  •  ${preMin > 0 ? '${preMin}m before' : 'At time'}';

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: p.subtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 13.5),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(sub, style: TextStyle(color: p.muted, fontSize: 11.5)),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: p.surface2,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.border),
                              ),
                              child: Text(
                                cd,
                                style: TextStyle(color: p.accent, fontSize: 11.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.check_circle_outline_rounded, size: 20, color: p.success),
                              tooltip: 'Mark done',
                              onPressed: () async {
                                final updated = await NativeBridge.completeReminder(id);
                                widget.onRemindersChanged(updated);
                              },
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.delete_outline_rounded, size: 19, color: p.muted),
                              tooltip: 'Delete',
                              onPressed: () async {
                                final updated = await NativeBridge.deleteReminder(id);
                                widget.onRemindersChanged(updated);
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 7-day trend chart
            EmberCard(
              p: p,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('7-Day Activity', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16)),
                      Text(
                        'Tap a day',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 170,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return GestureDetector(
                          onTapUp: (details) {
                            final w = constraints.maxWidth;
                            final idx = ((details.localPosition.dx / w) * 7).floor().clamp(0, 6);
                            widget.onSelectDay(idx);
                          },
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size(constraints.maxWidth, 170),
                              painter: _SevenDayChartPainter(
                                p: p,
                                values: dailySeconds,
                                labels: dailyLabels,
                                selectedIndex: widget.selectedDayOffset,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Hourly slots
            EmberCard(
              p: p,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Peak Hours', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text('Hourly screen time distribution (00:00 – 23:00)', style: TextStyle(color: p.muted, fontSize: 12)),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 76,
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: const Size(double.infinity, 76),
                        painter: _HourlyPainter(p: p, hourly: hourlySeconds),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Top Apps with Opens count
            EmberCard(
              p: p,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Top Apps', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 18)),
                      Text(
                        '${topApps.length} apps · $totalAppOpens opens',
                        style: TextStyle(color: p.text, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (topApps.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        hasPerm ? 'No foreground app activity recorded for this day yet.' : 'Enable Usage Access above to populate top apps.',
                        style: TextStyle(color: p.muted, fontSize: 13),
                      ),
                    )
                  else
                    ...topApps.map((app) {
                      final pkg = app['packageName'] as String? ?? '';
                      final name = app['name'] as String? ?? pkg;
                      final cat = app['category'] as String? ?? 'Other';
                      final sec = (app['seconds'] as num?)?.toInt() ?? 0;
                      final opens = (app['opens'] as num?)?.toInt() ?? 1;
                      final isBlocked = app['isManuallyBlocked'] == true;
                      final canBlock = pkg != 'com.sarthakpanda.focusguard' && pkg != 'com.android.settings';
                      final b64 = app['iconBase64'] as String? ?? '';
                      final bytes = _decodeIcon(pkg, b64);
                      final ratio = (sec / maxAppSec).clamp(0.04, 1.0);
                      final openLabel = opens == 1 ? '1 open' : '$opens opens';

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: p.subtle,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: p.border),
                              ),
                              child: bytes != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(9),
                                      child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
                                    )
                                  : Icon(Icons.apps_rounded, color: p.accent, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        formatDuration(sec),
                                        style: TextStyle(
                                          color: p.text,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(4),
                                          child: TweenAnimationBuilder<double>(
                                            tween: Tween<double>(end: ratio),
                                            duration: const Duration(milliseconds: 420),
                                            curve: Curves.easeOutCubic,
                                            builder: (_, v, _) => LinearProgressIndicator(
                                              value: v,
                                              minHeight: 5,
                                              backgroundColor: p.subtle,
                                              valueColor: AlwaysStoppedAnimation<Color>(p.accent),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text('$cat · $openLabel', style: TextStyle(color: p.muted, fontSize: 11)),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (canBlock) ...[
                              const SizedBox(width: 8),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () async {
                                  final next = !isBlocked;
                                  setState(() {
                                    app['isManuallyBlocked'] = next;
                                    app['isBlocked'] = next;
                                  });
                                  await NativeBridge.toggleBlockedPackage(pkg, next, instant: true);
                                  if (next && context.mounted) {
                                    final perms = await NativeBridge.getPermissionsStatus();
                                    if (perms['accessibility'] != true && context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          backgroundColor: p.surface2,
                                          content: Text('Enable Accessibility Guard to block $name immediately.', style: TextStyle(color: p.text)),
                                          action: SnackBarAction(
                                            label: 'Enable',
                                            textColor: p.accent,
                                            onPressed: () => NativeBridge.requestPermission('accessibility'),
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                  widget.onRefresh();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    gradient: isBlocked ? p.heroGradient : null,
                                    color: isBlocked ? null : p.subtle,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: isBlocked ? p.heroBorder : p.border),
                                  ),
                                  child: Text(
                                    isBlocked ? 'Blocked' : 'Block',
                                    style: TextStyle(
                                      color: isBlocked ? p.heroFg : p.muted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyLimitRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color ringColor;

  _DailyLimitRingPainter({
    required this.progress,
    required this.trackColor,
    required this.ringColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 14;
    const strokeW = 16.0;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW,
    );

    if (progress > 0.001) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -1.5707963267948966, // -pi/2 (12 o'clock)
        6.283185307179586 * progress.clamp(0.02, 1.0),
        false,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DailyLimitRingPainter old) =>
      old.progress != progress || old.trackColor != trackColor || old.ringColor != ringColor;
}

class _SevenDayChartPainter extends CustomPainter {
  final EmberPalette p;
  final List<int> values;
  final List<String> labels;
  final int selectedIndex;

  _SevenDayChartPainter({
    required this.p,
    required this.values,
    required this.labels,
    required this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final maxVal = values.fold<int>(1, (a, b) => a > b ? a : b).toDouble();
    const bottomPad = 24.0;
    const topPad = 14.0;
    final chartH = size.height - bottomPad - topPad;
    final slotW = size.width / 7.0;
    final barW = (slotW * 0.48).clamp(16.0, 34.0);

    final pts = <Offset>[];
    for (int i = 0; i < 7; i++) {
      final frac = (values[i] / maxVal).clamp(0.05, 1.0);
      final h = chartH * frac;
      final cx = slotW * i + slotW / 2.0;
      final top = topPad + (chartH - h);
      pts.add(Offset(cx, top));

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - barW / 2.0, top, barW, h),
        const Radius.circular(8),
      );

      if (i == selectedIndex) {
        final halo = RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - barW / 2.0 - 3, top - 3, barW + 6, h + 6),
          const Radius.circular(11),
        );
        canvas.drawRRect(halo, Paint()..color = p.success.withValues(alpha: 0.24));
        canvas.drawRRect(rect, Paint()..color = p.success);
      } else {
        canvas.drawRRect(rect, Paint()..color = p.barIdle);
      }

      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            color: i == selectedIndex ? p.text : p.muted,
            fontSize: 11,
            fontWeight: i == selectedIndex ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2.0, size.height - 18));
    }

    if (pts.length == 7) {
      final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 0; i < pts.length - 1; i++) {
        final midX = (pts[i].dx + pts[i + 1].dx) / 2.0;
        linePath.cubicTo(midX, pts[i].dy, midX, pts[i + 1].dy, pts[i + 1].dx, pts[i + 1].dy);
      }
      final areaPath = Path.from(linePath)
        ..lineTo(pts.last.dx, topPad + chartH)
        ..lineTo(pts.first.dx, topPad + chartH)
        ..close();

      canvas.drawPath(
        areaPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              p.accent.withValues(alpha: 0.22),
              p.accent.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(0, topPad, size.width, chartH)),
      );
      canvas.drawPath(
        linePath,
        Paint()
          ..color = p.accent.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SevenDayChartPainter old) =>
      old.selectedIndex != selectedIndex || old.values != values || old.p.isDark != p.isDark;
}

class _HourlyPainter extends CustomPainter {
  final EmberPalette p;
  final List<int> hourly;
  _HourlyPainter({required this.p, required this.hourly});

  @override
  void paint(Canvas canvas, Size size) {
    final maxVal = hourly.fold<int>(1, (a, b) => a > b ? a : b).toDouble();
    final slotW = size.width / 24.0;
    final barW = (slotW * 0.62).clamp(4.0, 12.0);
    final hMax = size.height - 18.0;

    for (int i = 0; i < 24; i++) {
      final frac = (hourly[i] / maxVal).clamp(0.06, 1.0);
      final h = hMax * frac;
      final cx = slotW * i + slotW / 2.0;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - barW / 2.0, hMax - h, barW, h),
        const Radius.circular(4),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = hourly[i] > 0 ? p.accent : p.subtle,
      );
      if (i % 6 == 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${i.toString().padLeft(2, '0')}h',
            style: TextStyle(color: p.muted, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2.0, size.height - 14));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourlyPainter old) => old.hourly != hourly || old.p.isDark != p.isDark;
}
