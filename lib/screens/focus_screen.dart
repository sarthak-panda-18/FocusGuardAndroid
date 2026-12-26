import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/ember_theme.dart';

class FocusScreen extends StatefulWidget {
  final EmberPalette palette;
  final Map<String, dynamic> state;
  final ValueListenable<Map<String, dynamic>?> liveTickListenable;
  final Map<String, bool> permissions;
  final ValueChanged<int>? onResetFocusTick;
  final VoidCallback onRefreshState;

  const FocusScreen({
    super.key,
    required this.palette,
    required this.state,
    required this.liveTickListenable,
    required this.permissions,
    this.onResetFocusTick,
    required this.onRefreshState,
  });

  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  int _selectedMinutes = 45;
  bool _blockSocial = true;
  bool _blockAdult = true;
  bool _blockGambling = true;
  bool _blockApps = true;
  bool _strictMode = false;
  bool _studyYouTubeOnly = false;
  bool _pomodoroEnabled = false;
  List<String> _selectedFields = ['Computer Science & IT'];
  String? _selectedSubject;
  bool _busy = false;
  String _statusMessage = '';
  bool _hydrated = false;

  late final TextEditingController _customMinCtrl;
  late final TextEditingController _breakMinCtrl;
  late final TextEditingController _studyTopicsCtrl;
  late final TextEditingController _customDomainsCtrl;
  late final TextEditingController _customAppsCtrl;

  @override
  void initState() {
    super.initState();
    _customMinCtrl = TextEditingController(text: '45');
    _breakMinCtrl = TextEditingController(text: '5');
    _studyTopicsCtrl = TextEditingController();
    _customDomainsCtrl = TextEditingController();
    _customAppsCtrl = TextEditingController();
    _syncFromState();
  }

  @override
  void didUpdateWidget(covariant FocusScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_hydrated && widget.state.isNotEmpty) {
      _syncFromState();
      return;
    }
    // Always sync live session flags (strictMode, selectedMinutes, pomodoro) when changed externally (e.g. by AI Assistant!)
    final o = oldWidget.state;
    final n = widget.state;
    if (n['strictMode'] != o['strictMode'] ||
        n['isActive'] != o['isActive'] ||
        n['selectedMinutes'] != o['selectedMinutes'] ||
        n['pomodoroEnabled'] != o['pomodoroEnabled']) {
      _strictMode = n['strictMode'] == true;
      _pomodoroEnabled = n['pomodoroEnabled'] == true;
      final minVal = ((n['selectedMinutes'] as num?)?.toInt() ?? _selectedMinutes).clamp(1, 720);
      if (minVal != _selectedMinutes) {
        _selectedMinutes = minVal;
        _customMinCtrl.text = '$_selectedMinutes';
      }
    }
  }

  void _syncFromState() {
    final s = widget.state;
    if (s.isEmpty) return;
    _hydrated = true;
    _selectedMinutes = ((s['selectedMinutes'] as num?)?.toInt() ?? 45).clamp(1, 720);
    _customMinCtrl.text = '$_selectedMinutes';
    _blockSocial = s['blockSocial'] != false;
    _blockAdult = s['blockAdult'] != false;
    _blockGambling = s['blockGambling'] != false;
    _blockApps = s['blockApps'] != false;
    _strictMode = s['strictMode'] == true;
    _studyYouTubeOnly = s['studyYouTubeOnly'] == true;
    _pomodoroEnabled = s['pomodoroEnabled'] == true;
    _pomodoroBreakCtrlSafe(s);
    final rawFields = (s['studyFields'] ?? '').toString().trim();
    if (rawFields.isNotEmpty) {
      final parsed = rawFields.split('|').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      if (parsed.isNotEmpty) _selectedFields = parsed;
    } else {
      final idx = ((s['selectedStudyFieldIndex'] as num?)?.toInt() ?? 0).clamp(0, NativeBridge.studyCatalog.length - 1);
      _selectedFields = [NativeBridge.studyCatalog[idx].name];
    }
    _studyTopicsCtrl.text = (s['studyTopics'] ?? '').toString();
    _customDomainsCtrl.text = (s['customDomains'] ?? '').toString();
    _customAppsCtrl.text = (s['customApps'] ?? '').toString();
  }

  void _pomodoroBreakCtrlSafe(Map<String, dynamic> s) {
    _breakMinCtrl.text = '${(s['pomodoroBreakMin'] as num?)?.toInt() ?? 5}';
  }

  @override
  void dispose() {
    _customMinCtrl.dispose();
    _breakMinCtrl.dispose();
    _studyTopicsCtrl.dispose();
    _customDomainsCtrl.dispose();
    _customAppsCtrl.dispose();
    super.dispose();
  }

  void _setMinutes(int mins) {
    final clamped = mins.clamp(5, 360);
    setState(() {
      _selectedMinutes = clamped;
      _customMinCtrl.text = '$clamped';
    });
    NativeBridge.updateSettings({'selected_minutes': clamped});
  }

  Future<void> _saveToggle(String key, bool val, VoidCallback assign) async {
    setState(assign);
    await NativeBridge.updateSettings({key: val});
    widget.onRefreshState();
  }

  void _appendStudySubject(String? subject) {
    if (subject == null || subject.trim().isEmpty) return;
    final current = _studyTopicsCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (!current.any((t) => t.toLowerCase() == subject.toLowerCase())) {
      current.add(subject);
      _studyTopicsCtrl.text = current.join(', ');
      NativeBridge.updateSettings({'study_topics': _studyTopicsCtrl.text});
    }
    setState(() => _selectedSubject = null);
  }

  Future<void> _refreshBlocklists() async {
    setState(() {
      _busy = true;
      _statusMessage = 'Updating blocklists...';
    });
    final ok = await NativeBridge.refreshBlocklists();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _statusMessage = ok ? 'Updated Blocklists' : 'Could not reach remote lists; using built-in & cached lists.';
    });
  }

  Future<void> _toggleSession() async {
    final tick = widget.liveTickListenable.value;
    final isActive = (tick?['isActive'] ?? widget.state['isActive']) == true;
    if (isActive) {
      if (_strictMode) {
        setState(() => _statusMessage = 'Strict Mode is active — wait for timer completion.');
        return;
      }
      final baseMinutes = (int.tryParse(_customMinCtrl.text.trim()) ?? _selectedMinutes).clamp(1, 720);
      // Reset UI immediately to base timing with zero freeze while services stop asynchronously
      widget.onResetFocusTick?.call(baseMinutes);
      setState(() {
        _selectedMinutes = baseMinutes;
        _statusMessage = 'Focus session stopped.';
      });
      final ok = await NativeBridge.stopFocus();
      if (!mounted) return;
      if (ok) {
        widget.onRefreshState();
      } else {
        setState(() => _statusMessage = 'Strict Mode is active — wait for timer completion.');
        widget.onRefreshState();
      }
      return;
    }

    // Warn if Display Over Apps is missing so blocked apps lock reliably (no Accessibility needed — safe for UPI/banking apps).
    final hasOverlay = widget.permissions['overlay'] == true;
    if ((_blockSocial || _blockApps || _studyYouTubeOnly) && !hasOverlay && mounted) {
      final p = widget.palette;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: p.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: p.border)),
          title: Text('Allow Display Over Apps', style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
          content: Text(
            'Grant "Display over other apps" so Focus-Guard can immediately lock blocked apps without needing Accessibility permission.',
            style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Start anyway', style: TextStyle(color: p.muted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.heroMid),
              onPressed: () {
                Navigator.pop(ctx, false);
                NativeBridge.requestPermission('overlay');
              },
              child: const Text('Grant Overlay'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    final parsedMin = int.tryParse(_customMinCtrl.text.trim()) ?? _selectedMinutes;
    final parsedBreak = int.tryParse(_breakMinCtrl.text.trim()) ?? 5;
    setState(() => _busy = true);
    await NativeBridge.startFocus({
      'minutes': parsedMin.clamp(1, 720),
      'blockSocial': _blockSocial,
      'blockAdult': _blockAdult,
      'blockGambling': _blockGambling,
      'blockApps': _blockApps,
      'strictMode': _strictMode,
      'studyYouTubeOnly': _studyYouTubeOnly,
      'studyTopics': _studyTopicsCtrl.text,
      'pomodoroEnabled': _pomodoroEnabled,
      'pomodoroBreakMin': parsedBreak.clamp(1, 60),
      'customDomains': _customDomainsCtrl.text,
      'customApps': _customAppsCtrl.text,
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _statusMessage = 'Focus Shield started for ${parsedMin.clamp(1, 720)}m.';
    });
    widget.onRefreshState();
  }

  Future<void> _openAppPickerSheet() async {
    final p = widget.palette;
    final apps = await NativeBridge.getInstalledApps();
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: p.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) => DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.72,
            maxChildSize: 0.9,
            builder: (_, ctrl) => Column(
              children: [
                const SizedBox(height: 12),
                Container(width: 44, height: 4, decoration: BoxDecoration(color: p.border, borderRadius: BorderRadius.circular(2))),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(child: Text('Distracting Apps List', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 17))),
                      TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Done', style: TextStyle(color: p.accent))),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: ctrl,
                    itemCount: apps.length,
                    itemBuilder: (_, idx) {
                      final a = apps[idx];
                      final pkg = a['packageName'].toString();
                      final name = a['name'].toString();
                      final blocked = a['isBlocked'] == true;
                      final b64 = (a['iconBase64'] ?? '').toString();
                      return SwitchListTile(
                        activeThumbColor: p.accent,
                        secondary: b64.isNotEmpty
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(base64Decode(b64), width: 34, height: 34),
                              )
                            : Icon(Icons.apps, color: p.accent),
                        title: Text(name, style: TextStyle(color: p.text, fontSize: 14)),
                        value: blocked,
                        onChanged: (val) async {
                          await NativeBridge.toggleBlockedPackage(pkg, val);
                          setModalState(() => a['isBlocked'] = val);
                          widget.onRefreshState();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = widget.palette;
    final availableSubjects = NativeBridge.getSubjectsForFields(_selectedFields);

    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: widget.liveTickListenable,
      builder: (context, tick, _) {
        final isActive = (tick?['isActive'] ?? widget.state['isActive']) == true;
        final isPaused = (tick?['isPaused'] ?? widget.state['isPaused']) == true;
        final isBreak = (tick?['isBreakPhase'] ?? widget.state['isBreakPhase']) == true;
        final totalSec = ((tick?['totalSeconds'] ?? widget.state['totalSeconds']) as num?)?.toInt() ?? (_selectedMinutes * 60);
        final endMs = (widget.state['endTimeMs'] as num?)?.toInt() ?? 0;
        final pausedRem = (widget.state['pausedRemainingSeconds'] as num?)?.toInt() ?? 0;
        final fallbackRemain = isActive
            ? (isPaused
                ? pausedRem.clamp(0, 86400)
                : ((endMs - DateTime.now().millisecondsSinceEpoch) / 1000).floor().clamp(0, 86400))
            : (_selectedMinutes * 60);
        final remainSec = (tick?['remainingSeconds'] as num?)?.toInt() ?? fallbackRemain;
        final progress = isActive && totalSec > 0 ? (remainSec / totalSec).clamp(0.0, 1.0) : 1.0;

        final streakDays = (tick?['streakDays'] ?? widget.state['streakDays'] as num?)?.toInt() ?? 0;
        final bestStreak = (widget.state['bestStreak'] as num?)?.toInt() ?? 0;
        final completed = (tick?['completedCount'] ?? widget.state['completedCount'] as num?)?.toInt() ?? 0;

        return EmberResponsiveFrame(
          child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        // Timer Hero Card
        EmberCard(
          p: p,
          child: Column(
            children: [
              Text(
                isActive
                    ? (isPaused
                        ? 'Focus mode paused'
                        : isBreak
                            ? 'Pomodoro break'
                            : 'Focus mode active')
                    : 'Ready to focus',
                style: TextStyle(color: p.text, fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: 176,
                height: 176,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: const Size(176, 176),
                        painter: _TimerRingPainter(
                          progress: progress,
                          trackColor: p.subtle,
                          ringColor: isPaused ? p.warning : (isBreak ? p.success : p.accent),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formatClock(isActive ? remainSec : (_selectedMinutes * 60)),
                          style: TextStyle(color: p.text, fontSize: 32, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          isActive
                              ? (isPaused ? 'Paused' : isBreak ? 'Break countdown' : 'Focus countdown')
                              : 'Session duration',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (!isActive)
                EmberHeroButton(
                  p: p,
                  label: 'Start focus',
                  icon: Icons.play_arrow_rounded,
                  onPressed: _busy ? null : _toggleSession,
                )
              else if (_strictMode)
                Column(
                  children: [
                    EmberHeroButton(
                      p: p,
                      label: widget.state['isEmergencyBreak'] == true
                          ? 'Emergency break (5m active)'
                          : 'Locked (Strict Mode)',
                      icon: widget.state['isEmergencyBreak'] == true
                          ? Icons.pause_circle_outline_rounded
                          : Icons.lock,
                      onPressed: _busy ? null : _toggleSession,
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.state['emergencyBreakUsed'] == true ? p.muted : p.warning,
                          side: BorderSide(color: p.border),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: (_busy || widget.state['emergencyBreakUsed'] == true)
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                final ok = await NativeBridge.startEmergencyBreak();
                                if (!mounted) return;
                                setState(() {
                                  _busy = false;
                                  _statusMessage = ok
                                      ? '5-minute emergency break started. Strict Mode resumes automatically.'
                                      : 'Emergency break already used for this session.';
                                });
                                widget.onRefreshState();
                              },
                        icon: const Icon(Icons.timer_outlined, size: 18),
                        label: Text(
                          widget.state['emergencyBreakUsed'] == true
                              ? 'Emergency break used'
                              : 'Emergency break (5 min)',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: isPaused
                          ? EmberHeroButton(
                              p: p,
                              height: 46,
                              label: 'Resume',
                              icon: Icons.play_arrow_rounded,
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      await NativeBridge.resumeFocus();
                                      if (!mounted) return;
                                      setState(() => _statusMessage = 'Focus session resumed.');
                                      widget.onRefreshState();
                                    },
                            )
                          : SizedBox(
                              height: 46,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.warning,
                                  backgroundColor: p.surface2,
                                  side: BorderSide(color: p.warning.withValues(alpha: 0.65)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: _busy
                                    ? null
                                    : () async {
                                        await NativeBridge.pauseFocus();
                                        if (!mounted) return;
                                        setState(() => _statusMessage = 'Focus session paused.');
                                        widget.onRefreshState();
                                      },
                                icon: Icon(Icons.pause_rounded, size: 19, color: p.warning),
                                label: const Text('Pause', style: TextStyle(fontWeight: FontWeight.w600)),
                              ),
                            ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: isPaused
                          ? SizedBox(
                              height: 46,
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: p.text,
                                  backgroundColor: p.surface2,
                                  side: BorderSide(color: p.border),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                onPressed: _busy ? null : _toggleSession,
                                icon: Icon(Icons.stop_rounded, size: 19, color: p.warning),
                                label: const Text('Stop focus', style: TextStyle(fontWeight: FontWeight.w600)),
                              ),
                            )
                          : EmberHeroButton(
                              p: p,
                              height: 46,
                              label: 'Stop focus',
                              icon: Icons.stop_rounded,
                              onPressed: _busy ? null : _toggleSession,
                            ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.text,
                    backgroundColor: p.surface2,
                    side: BorderSide(color: p.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _busy ? null : _refreshBlocklists,
                  child: const Text('Update blocklists', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
              if (_statusMessage.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _statusMessage,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Streak Card
        EmberCard(
          p: p,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Focus streak', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 15)),
                  Text('Best: ${bestStreak}d • $completed completed', style: TextStyle(color: p.muted, fontSize: 12.5)),
                ],
              ),
              Row(
                children: [
                  Icon(Icons.bolt_rounded, color: p.accent, size: 20),
                  const SizedBox(width: 4),
                  Text('$streakDays days', style: TextStyle(color: p.accent, fontWeight: FontWeight.w700, fontSize: 15)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Session Length Card
        EmberCard(
          p: p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Session length', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                  SizedBox(
                    width: 68,
                    child: TextField(
                      controller: _customMinCtrl,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14),
                      decoration: InputDecoration(
                        isDense: true,
                        suffixText: 'm',
                        suffixStyle: TextStyle(color: p.muted, fontSize: 12),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                        filled: true,
                        fillColor: p.surface2,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: p.border)),
                      ),
                      onChanged: (v) {
                        final n = int.tryParse(v);
                        if (n != null && n >= 1 && n <= 360) {
                          setState(() => _selectedMinutes = n);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [25, 45, 60, 90].map((m) {
                  final sel = _selectedMinutes == m;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: GestureDetector(
                        onTap: () => _setMinutes(m),
                        child: Container(
                          height: 40,
                          decoration: BoxDecoration(
                            gradient: sel ? p.heroGradient : null,
                            color: sel ? null : p.surface2,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: sel ? p.heroBorder : p.border),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${m}m',
                            style: TextStyle(
                              color: sel ? p.heroFg : p.text,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: p.border)),
                    onPressed: () => _setMinutes(_selectedMinutes - 5),
                    child: const Text('-5m'),
                  ),
                  Expanded(
                    child: Slider(
                      value: _selectedMinutes.toDouble().clamp(5, 180),
                      min: 5,
                      max: 180,
                      activeColor: p.accent,
                      inactiveColor: p.subtle,
                      onChanged: (v) => _setMinutes((v / 5).round() * 5),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: p.border)),
                    onPressed: () => _setMinutes(_selectedMinutes + 5),
                    child: const Text('+5m'),
                  ),
                ],
              ),
              const Divider(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pomodoro cycles', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14)),
                        Text('Auto-switches to break then starts next focus round', style: TextStyle(color: p.muted, fontSize: 11.5)),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: TextField(
                      controller: _breakMinCtrl,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.text, fontSize: 13),
                      decoration: InputDecoration(
                        isDense: true,
                        suffixText: 'm',
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        filled: true,
                        fillColor: p.surface2,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: p.border)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    activeThumbColor: p.accent,
                    value: _pomodoroEnabled,
                    onChanged: (v) => _saveToggle('pomodoro_enabled', v, () => _pomodoroEnabled = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // What to Block Card
        EmberCard(
          p: p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('What to block', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                  TextButton.icon(
                    onPressed: _openAppPickerSheet,
                    icon: Icon(Icons.apps_rounded, color: p.accent, size: 17),
                    label: Text('Manage apps', style: TextStyle(color: p.accent, fontSize: 12.5)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _CategoryToggleCard(
                p: p,
                icon: Icons.groups_rounded,
                title: 'Social media',
                subtitle: 'Instagram, TikTok, Reddit, Discord, WhatsApp',
                selected: _blockSocial,
                onTap: () => _saveToggle('block_social', !_blockSocial, () => _blockSocial = !_blockSocial),
              ),
              const SizedBox(height: 10),
              _CategoryToggleCard(
                p: p,
                icon: Icons.verified_user_outlined,
                title: 'Safe & 18+ filter',
                subtitle: 'Explicit & harmful websites',
                selected: _blockAdult,
                onTap: () => _saveToggle('block_adult', !_blockAdult, () => _blockAdult = !_blockAdult),
              ),
              const SizedBox(height: 10),
              _CategoryToggleCard(
                p: p,
                icon: Icons.casino_outlined,
                title: 'Gambling sites',
                subtitle: 'Betting and casino domains',
                selected: _blockGambling,
                onTap: () => _saveToggle('block_gambling', !_blockGambling, () => _blockGambling = !_blockGambling),
              ),
              const SizedBox(height: 10),
              _CategoryToggleCard(
                p: p,
                icon: Icons.videogame_asset_off_outlined,
                title: 'Distracting apps',
                subtitle: 'Selected mobile apps & games',
                selected: _blockApps,
                onTap: () => _saveToggle('block_apps', !_blockApps, () => _blockApps = !_blockApps),
              ),
              const SizedBox(height: 12),
              Text('Custom sites or keywords (comma-separated)', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(height: 6),
              TextField(
                controller: _customDomainsCtrl,
                style: TextStyle(color: p.text, fontSize: 13.5),
                decoration: InputDecoration(
                  hintText: 'e.g. twitch.tv, reels, netflix.com',
                  hintStyle: TextStyle(color: p.muted.withValues(alpha: 0.65), fontSize: 13),
                  filled: true,
                  fillColor: p.surface2,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                ),
                onChanged: (v) => NativeBridge.updateSettings({'custom_domains': v}),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Study-Only YouTube Card
        EmberCard(
          p: p,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Study-only YouTube', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                        Text(
                          'Blocks Shorts, cartoons, gaming, and entertainment tabs automatically.',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    activeThumbColor: p.accent,
                    value: _studyYouTubeOnly,
                    onChanged: (v) => _saveToggle('study_yt_only', v, () => _studyYouTubeOnly = v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('Fields of study (choose multiple)', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: NativeBridge.studyCatalog.map((f) {
                  final selected = _selectedFields.contains(f.name);
                  return FilterChip(
                    selected: selected,
                    showCheckmark: true,
                    checkmarkColor: p.heroFg,
                    selectedColor: p.heroMid,
                    backgroundColor: p.surface2,
                    side: BorderSide(color: selected ? p.heroBorder : p.border),
                    label: Text(
                      f.name,
                      style: TextStyle(
                        color: selected ? p.heroFg : p.text,
                        fontSize: 12.5,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                    onSelected: (isOn) {
                      setState(() {
                        if (isOn) {
                          if (!_selectedFields.contains(f.name)) _selectedFields = [..._selectedFields, f.name];
                        } else if (_selectedFields.length > 1) {
                          _selectedFields = _selectedFields.where((x) => x != f.name).toList();
                        }
                        if (_selectedSubject != null && !NativeBridge.getSubjectsForFields(_selectedFields).contains(_selectedSubject)) {
                          _selectedSubject = null;
                        }
                      });
                      NativeBridge.updateSettings({'study_fields': _selectedFields.join('|')});
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Text('Pick subject from selected fields', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: availableSubjects.contains(_selectedSubject) ? _selectedSubject : null,
                hint: Text('Select a subject...', style: TextStyle(color: p.muted)),
                dropdownColor: p.surface2,
                style: TextStyle(color: p.text, fontSize: 14),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: p.surface2,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                ),
                items: availableSubjects.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: _appendStudySubject,
              ),
              const SizedBox(height: 10),
              Text('Allowed study topics / custom subject', style: TextStyle(color: p.muted, fontSize: 12)),
              const SizedBox(height: 6),
              TextField(
                controller: _studyTopicsCtrl,
                style: TextStyle(color: p.text, fontSize: 13.5),
                decoration: InputDecoration(
                  hintText: 'e.g. computer networks, dbms, organic chemistry',
                  hintStyle: TextStyle(color: p.muted.withValues(alpha: 0.65), fontSize: 13),
                  filled: true,
                  fillColor: p.surface2,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                ),
                onChanged: (v) => NativeBridge.updateSettings({'study_topics': v}),
              ),
              const Divider(height: 20),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: p.accent,
                title: Text('Strict Mode', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14.5)),
                subtitle: Text('Locks Stop focus until countdown finishes', style: TextStyle(color: p.muted, fontSize: 12)),
                value: _strictMode,
                onChanged: isActive ? null : (v) => _saveToggle('strict_mode', v, () => _strictMode = v),
              ),
            ],
          ),
        ),
      ],
          ),
        );
      },
    );
  }
}

class _CategoryToggleCard extends StatelessWidget {
  final EmberPalette p;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryToggleCard({
    required this.p,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedScale(
        scale: selected ? 1.0 : 0.99,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        child: Container(
          padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          gradient: selected ? p.heroGradient : null,
          color: selected ? null : p.surface2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? p.heroBorder : p.border),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: selected ? Colors.black.withValues(alpha: 0.22) : p.subtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: selected ? p.heroFg : p.accent, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: selected ? p.heroFg : p.text, fontWeight: FontWeight.w600, fontSize: 14.5),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(color: selected ? p.heroFg.withValues(alpha: 0.85) : p.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.circle_outlined,
              color: selected ? p.heroFg : p.muted,
              size: 20,
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _TimerRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color ringColor;

  _TimerRingPainter({required this.progress, required this.trackColor, required this.ringColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 12;

    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12;
    canvas.drawCircle(center, radius, track);

    final arc = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _TimerRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.ringColor != ringColor;
}
