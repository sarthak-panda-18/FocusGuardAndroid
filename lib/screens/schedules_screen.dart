import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/ember_theme.dart';

class SchedulesScreen extends StatefulWidget {
  final EmberPalette palette;
  final List<Map<String, dynamic>> schedules;
  final List<Map<String, dynamic>> reminders;
  final Map<String, bool> permissions;
  final ValueChanged<List<Map<String, dynamic>>> onSchedulesChanged;
  final ValueChanged<List<Map<String, dynamic>>> onRemindersChanged;
  final VoidCallback onRefreshState;

  const SchedulesScreen({
    super.key,
    required this.palette,
    required this.schedules,
    required this.reminders,
    required this.permissions,
    required this.onSchedulesChanged,
    required this.onRemindersChanged,
    required this.onRefreshState,
  });

  @override
  State<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends State<SchedulesScreen> with AutomaticKeepAliveClientMixin {
  static const List<String> _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const List<String> _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const int _weekdaysMask = 0x1F; // Mon..Fri
  static const int _everydayMask = 0x7F; // Mon..Sun

  final TextEditingController _labelCtrl = TextEditingController();
  final TextEditingController _remTitleCtrl = TextEditingController();
  final Map<String, Uint8List> _iconCache = {};
  final Set<String> _selectedPackages = {};

  TimeOfDay _startTime = const TimeOfDay(hour: 8, minute: 30);
  TimeOfDay _endTime = const TimeOfDay(hour: 17, minute: 0);
  int _daysMask = _weekdaysMask;
  String _error = '';
  bool _saving = false;
  List<Map<String, dynamic>> _installedApps = [];

  TimeOfDay _remTime = const TimeOfDay(hour: 19, minute: 0);
  int _remRepeatMask = _everydayMask; // Default: Every day (e.g. Study DSA at 7:00 PM daily)
  int _remPreMin = 5;
  String _remError = '';
  Timer? _countdownTimer;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadAppsQuietly();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.reminders.isNotEmpty) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _labelCtrl.dispose();
    _remTitleCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAppsQuietly() async {
    try {
      final apps = await NativeBridge.getInstalledApps();
      if (!mounted) return;
      setState(() {
        _installedApps = apps.where((a) {
          final pkg = (a['packageName'] ?? '').toString();
          return pkg.isNotEmpty &&
              pkg != 'com.sarthakpanda.focusguard' &&
              pkg != 'com.android.settings';
        }).toList();
      });
    } catch (_) {}
  }

  Uint8List? _decodeIcon(String pkg, String b64) {
    if (b64.isEmpty) return null;
    try {
      return _iconCache.putIfAbsent(pkg, () => base64Decode(b64));
    } catch (_) {
      return null;
    }
  }

  String _formatMinutes(int totalMinutes) {
    final safe = totalMinutes.clamp(0, 1439);
    final h24 = safe ~/ 60;
    final m = safe % 60;
    final ampm = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:${m.toString().padLeft(2, '0')} $ampm';
  }

  String _formatTimeOfDay(TimeOfDay t) => _formatMinutes(t.hour * 60 + t.minute);

  String _formatDaysMask(int mask) {
    if (mask == _everydayMask) return 'Every day';
    if (mask == _weekdaysMask) return 'Mon–Fri';
    if (mask == 0x60) return 'Sat–Sun';
    final out = <String>[];
    for (int i = 0; i < 7; i++) {
      if ((mask & (1 << i)) != 0) out.add(_dayNames[i]);
    }
    return out.isEmpty ? 'No days' : out.join(', ');
  }

  String _appNameForPackage(String pkg) {
    for (final a in _installedApps) {
      if (a['packageName'] == pkg) {
        return (a['name'] ?? pkg).toString();
      }
    }
    final parts = pkg.split('.');
    return parts.isNotEmpty ? parts.last : pkg;
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(context: context, initialTime: _startTime);
    if (picked != null && mounted) {
      setState(() {
        _startTime = picked;
        _error = '';
      });
    }
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(context: context, initialTime: _endTime);
    if (picked != null && mounted) {
      setState(() {
        _endTime = picked;
        _error = '';
      });
    }
  }

  Future<void> _openAppPicker() async {
    if (_installedApps.isEmpty) {
      await _loadAppsQuietly();
    }
    if (!mounted) return;
    final p = widget.palette;
    final tempSelected = Set<String>.from(_selectedPackages);
    String query = '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = _installedApps.where((a) {
              if (query.isEmpty) return true;
              final name = (a['name'] ?? '').toString().toLowerCase();
              final pkg = (a['packageName'] ?? '').toString().toLowerCase();
              return name.contains(query) || pkg.contains(query);
            }).toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              expand: false,
              builder: (_, scrollCtrl) {
                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Select apps to block',
                                  style: TextStyle(
                                    color: p.text,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${tempSelected.length} selected',
                                  style: TextStyle(color: p.muted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _selectedPackages
                                  ..clear()
                                  ..addAll(tempSelected);
                                _error = '';
                              });
                              Navigator.pop(ctx);
                            },
                            child: Text(
                              'Done',
                              style: TextStyle(
                                color: p.accent,
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        style: TextStyle(color: p.text, fontSize: 14),
                        decoration: InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded, color: p.muted, size: 20),
                          hintText: 'Search installed apps...',
                          hintStyle: TextStyle(color: p.muted, fontSize: 13.5),
                          filled: true,
                          fillColor: p.surface2,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: p.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: p.border),
                          ),
                        ),
                        onChanged: (v) => setSheetState(() => query = v.trim().toLowerCase()),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: filtered.isEmpty
                          ? Center(
                              child: Text(
                                'No apps found',
                                style: TextStyle(color: p.muted, fontSize: 13.5),
                              ),
                            )
                          : ListView.builder(
                              controller: scrollCtrl,
                              itemCount: filtered.length,
                              itemBuilder: (_, i) {
                                final app = filtered[i];
                                final pkg = (app['packageName'] ?? '').toString();
                                final name = (app['name'] ?? pkg).toString();
                                final b64 = (app['iconBase64'] ?? '').toString();
                                final iconBytes = _decodeIcon(pkg, b64);
                                final checked = tempSelected.contains(pkg);

                                return ListTile(
                                  leading: Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: p.subtle,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: p.border),
                                    ),
                                    child: iconBytes != null
                                        ? ClipRRect(
                                            borderRadius: BorderRadius.circular(9),
                                            child: Image.memory(iconBytes, fit: BoxFit.cover, gaplessPlayback: true),
                                          )
                                        : Icon(Icons.apps_rounded, color: p.accent, size: 20),
                                  ),
                                  title: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14),
                                  ),
                                  subtitle: Text(
                                    pkg,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.muted, fontSize: 11.5),
                                  ),
                                  trailing: Checkbox(
                                    activeColor: p.accent,
                                    checkColor: p.isDark ? p.bg : Colors.white,
                                    value: checked,
                                    onChanged: (val) {
                                      setSheetState(() {
                                        if (val == true) {
                                          tempSelected.add(pkg);
                                        } else {
                                          tempSelected.remove(pkg);
                                        }
                                      });
                                    },
                                  ),
                                  onTap: () {
                                    setSheetState(() {
                                      if (checked) {
                                        tempSelected.remove(pkg);
                                      } else {
                                        tempSelected.add(pkg);
                                      }
                                    });
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _saveSchedule() async {
    if (_saving) return;
    final startMin = _startTime.hour * 60 + _startTime.minute;
    final endMin = _endTime.hour * 60 + _endTime.minute;

    if (startMin == endMin) {
      setState(() => _error = 'Start and end time must be different.');
      return;
    }
    if (_daysMask == 0) {
      setState(() => _error = 'Select at least one day.');
      return;
    }
    if (_selectedPackages.isEmpty) {
      setState(() => _error = 'Pick at least one app to block.');
      return;
    }

    final label = _labelCtrl.text.trim().isEmpty ? 'Work hours' : _labelCtrl.text.trim();

    // Disclaimer warning before starting/saving a schedule
    final p = widget.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.lock_outline_rounded, color: p.warning, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Lock warning',
                style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Text(
          'Once "$label" (${_formatMinutes(startMin)} – ${_formatMinutes(endMin)}) starts, it will be locked and cannot be paused or deleted until its end time.\n\nOnly save this schedule if you are ready to commit.',
          style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: TextStyle(color: p.muted, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('I understand, save', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _saving = true;
      _error = '';
    });

    try {
      final updated = await NativeBridge.addSchedule(
        label: label,
        startMinutes: startMin,
        endMinutes: endMin,
        daysMask: _daysMask,
        packages: _selectedPackages.toList(),
      );
      if (!mounted) return;
      _labelCtrl.clear();
      setState(() {
        _selectedPackages.clear();
        _saving = false;
      });
      widget.onSchedulesChanged(updated);
      widget.onRefreshState();

      final perms = await NativeBridge.getPermissionsStatus();
      if (!mounted) return;
      if (perms['accessibility'] != true) {
        final p = widget.palette;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: p.surface2,
            content: Text(
              'Schedule saved. Enable Accessibility Guard so blocked apps redirect home automatically.',
              style: TextStyle(color: p.text),
            ),
            action: SnackBarAction(
              label: 'Enable',
              textColor: p.accent,
              onPressed: () => NativeBridge.requestPermission('accessibility'),
            ),
          ),
        );
      } else {
        final p = widget.palette;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: p.surface2,
            content: Text('Saved "$label" (${_formatMinutes(startMin)} – ${_formatMinutes(endMin)})', style: TextStyle(color: p.text)),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save schedule. Please try again.';
        });
      }
    }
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
      setState(() => _remError = 'Enter a reminder name (e.g. Study DSA).');
      return;
    }
    final now = DateTime.now();
    var eventDt = DateTime(now.year, now.month, now.day, _remTime.hour, _remTime.minute);
    if (eventDt.isBefore(now.add(const Duration(seconds: 10)))) {
      // Automatically schedule for the next day if today's time already passed
      eventDt = eventDt.add(const Duration(days: 1));
    }
    if (_remRepeatMask != 0) {
      for (int i = 0; i < 7; i++) {
        final bit = eventDt.weekday - 1; // Mon=1..Sun=7 -> 0..6
        if ((_remRepeatMask & (1 << bit)) != 0) break;
        eventDt = eventDt.add(const Duration(days: 1));
      }
    }

    final updated = await NativeBridge.addReminder(
      title: title,
      eventAtMs: eventDt.millisecondsSinceEpoch,
      preAlertMinutes: _remPreMin,
      repeatDaysMask: _remRepeatMask,
    );
    if (!mounted) return;
    _remTitleCtrl.clear();
    setState(() => _remError = '');
    widget.onRemindersChanged(updated);
    final p = widget.palette;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: p.surface2,
        content: Text(
          'Reminder "$title" set for ${_formatTimeOfDay(_remTime)} (${_formatRepeatLabel(_remRepeatMask)})',
          style: TextStyle(color: p.text),
        ),
      ),
    );
  }

  String _formatRepeatLabel(int mask) {
    if (mask == 0) return 'Once';
    if (mask == _everydayMask) return 'Every day';
    if (mask == _weekdaysMask) return 'Mon–Fri';
    return _formatDaysMask(mask);
  }

  String _formatReminderCountdown(int eventAtMs, bool dueSent) {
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

  String _formatReminderClockTime(int eventAtMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(eventAtMs);
    final hr12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    final now = DateTime.now();
    final dayLabel = (dt.year == now.year && dt.month == now.month && dt.day == now.day)
        ? 'Today'
        : 'Next';
    return '$dayLabel · $hr12:$min $ampm';
  }

  void _showLockedScheduleMessage() {
    final p = widget.palette;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: p.surface2,
        content: Text(
          'This schedule is active right now and cannot be paused or deleted until its end time.',
          style: TextStyle(color: p.text),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = widget.palette;
    final hasAccessibility = widget.permissions['accessibility'] == true;
    final activeCount = widget.schedules.where((s) => s['activeNow'] == true).length;

    return EmberResponsiveFrame(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 114),
        children: [
          // Calm Overview Banner
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: p.heroGradient,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: p.heroBorder),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.schedule_rounded, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeCount > 0 ? '$activeCount schedule active now' : 'Automatic daily boundaries',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Block distracting apps automatically during set hours — even when Focus Mode is off.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (!hasAccessibility) ...[
            EmberCard(
              p: p,
              child: Row(
                children: [
                  Icon(Icons.accessibility_new_rounded, color: p.warning, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Accessibility Guard needed', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 13.5)),
                        const SizedBox(height: 2),
                        Text('Required to enforce app schedules automatically.', style: TextStyle(color: p.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => NativeBridge.requestPermission('accessibility'),
                    child: Text('Enable', style: TextStyle(color: p.accent, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          // New Schedule Builder Card
          EmberCard(
            p: p,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.add_circle_outline_rounded, color: p.accent, size: 19),
                    const SizedBox(width: 8),
                    Text('New schedule', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16.5)),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _labelCtrl,
                  style: TextStyle(color: p.text, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Schedule name (e.g. College hours, Deep work)',
                    hintStyle: TextStyle(color: p.muted.withValues(alpha: 0.7), fontSize: 13),
                    filled: true,
                    fillColor: p.surface2,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.border)),
                  ),
                ),
                const SizedBox(height: 12),

                // Start / End time pickers
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _pickStartTime,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Start', style: TextStyle(color: p.muted, fontSize: 11.5)),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Icon(Icons.wb_sunny_outlined, size: 15, color: p.accent),
                                  const SizedBox(width: 6),
                                  Text(
                                    _formatTimeOfDay(_startTime),
                                    style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(Icons.arrow_forward_rounded, size: 18, color: p.muted),
                    ),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: _pickEndTime,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(
                            color: p.surface2,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('End', style: TextStyle(color: p.muted, fontSize: 11.5)),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Icon(Icons.nights_stay_outlined, size: 15, color: p.accent),
                                  const SizedBox(width: 6),
                                  Text(
                                    _formatTimeOfDay(_endTime),
                                    style: TextStyle(color: p.text, fontSize: 15, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Days header + quick presets
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Repeat on', style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600)),
                    Row(
                      children: [
                        GestureDetector(
                          onTap: () => setState(() => _daysMask = _weekdaysMask),
                          child: Text('Weekdays', style: TextStyle(color: p.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                        Text('  ·  ', style: TextStyle(color: p.muted, fontSize: 12)),
                        GestureDetector(
                          onTap: () => setState(() => _daysMask = _everydayMask),
                          child: Text('Every day', style: TextStyle(color: p.accent, fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(7, (i) {
                    final selected = (_daysMask & (1 << i)) != 0;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2.5),
                        child: AspectRatio(
                          aspectRatio: 1.0,
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _daysMask ^= (1 << i);
                                _error = '';
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              decoration: BoxDecoration(
                                gradient: selected ? p.heroGradient : null,
                                color: selected ? null : p.surface2,
                                shape: BoxShape.circle,
                                border: Border.all(color: selected ? p.heroBorder : p.border),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                _dayLetters[i],
                                style: TextStyle(
                                  color: selected ? Colors.white : p.muted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 14),

                // App picker button + selected count
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.text,
                    backgroundColor: p.surface2,
                    side: BorderSide(color: p.border),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _openAppPicker,
                  icon: Icon(Icons.apps_rounded, size: 18, color: p.accent),
                  label: Text(
                    _selectedPackages.isEmpty
                        ? 'Select apps to block'
                        : '${_selectedPackages.length} ${_selectedPackages.length == 1 ? 'app' : 'apps'} selected — edit',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),

                if (_selectedPackages.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _selectedPackages.take(6).map((pkg) {
                      return Chip(
                        backgroundColor: p.subtle,
                        side: BorderSide(color: p.border),
                        label: Text(
                          _appNameForPackage(pkg),
                          style: TextStyle(color: p.text, fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                        deleteIcon: Icon(Icons.close_rounded, size: 14, color: p.muted),
                        onDeleted: () => setState(() => _selectedPackages.remove(pkg)),
                        visualDensity: VisualDensity.compact,
                      );
                    }).toList(),
                  ),
                  if (_selectedPackages.length > 6)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '+${_selectedPackages.length - 6} more apps',
                        style: TextStyle(color: p.muted, fontSize: 11.5),
                      ),
                    ),
                ],

                if (_error.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_error, style: TextStyle(color: p.warning, fontSize: 12.5)),
                ],
                const SizedBox(height: 14),

                EmberHeroButton(
                  p: p,
                  height: 46,
                  label: _saving ? 'Saving...' : 'Save schedule',
                  icon: Icons.check_rounded,
                  onPressed: _saving ? null : _saveSchedule,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Saved schedules list
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 8),
            child: Text(
              'Your schedules (${widget.schedules.length})',
              style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
          if (widget.schedules.isEmpty)
            EmberCard(
              p: p,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  children: [
                    Icon(Icons.event_available_rounded, size: 32, color: p.muted.withValues(alpha: 0.7)),
                    const SizedBox(height: 8),
                    Text(
                      'No schedules yet',
                      style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Create one above — like 8:30 AM – 5:00 PM on weekdays — to stay protected automatically.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.4),
                    ),
                  ],
                ),
              ),
            )
          else
            ...widget.schedules.map((s) {
              final id = (s['id'] as num).toInt();
              final label = (s['label'] ?? 'Schedule').toString();
              final startMin = (s['startMinutes'] as num?)?.toInt() ?? 510;
              final endMin = (s['endMinutes'] as num?)?.toInt() ?? 1020;
              final daysMask = (s['daysMask'] as num?)?.toInt() ?? _weekdaysMask;
              final enabled = s['enabled'] == true;
              final activeNow = s['activeNow'] == true;
              final pkgs = ((s['packages'] as List?) ?? []).map((e) => e.toString()).toList();

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: EmberCard(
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
                                Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      label,
                                      style: TextStyle(
                                        color: p.text,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (activeNow)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: p.success.withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(999),
                                          border: Border.all(color: p.success.withValues(alpha: 0.45)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.lock_rounded, size: 10.5, color: p.success),
                                            const SizedBox(width: 3),
                                            Text(
                                              'Active · Locked',
                                              style: TextStyle(
                                                color: p.success,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${_formatMinutes(startMin)} – ${_formatMinutes(endMin)}',
                                  style: TextStyle(
                                    color: p.accent,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            activeThumbColor: activeNow ? p.muted : p.accent,
                            value: enabled,
                            onChanged: (val) async {
                              if (activeNow && !val) {
                                _showLockedScheduleMessage();
                                return;
                              }
                              final res = await NativeBridge.toggleSchedule(id, val);
                              widget.onSchedulesChanged(res.schedules);
                              if (!res.ok && mounted) _showLockedScheduleMessage();
                              widget.onRefreshState();
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_formatDaysMask(daysMask)}  ·  ${pkgs.length} ${pkgs.length == 1 ? 'app' : 'apps'} blocked',
                              style: TextStyle(color: p.muted, fontSize: 12.5),
                            ),
                          ),
                          if (activeNow)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.lock_outline_rounded, color: p.muted, size: 19),
                              tooltip: 'Locked while active',
                              onPressed: _showLockedScheduleMessage,
                            )
                          else
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.delete_outline_rounded, color: p.muted, size: 20),
                              tooltip: 'Delete schedule',
                              onPressed: () async {
                                final res = await NativeBridge.deleteSchedule(id);
                                widget.onSchedulesChanged(res.schedules);
                                if (!res.ok && mounted) _showLockedScheduleMessage();
                                widget.onRefreshState();
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),

          const SizedBox(height: 16),

          // Daily / Repeating Reminders inside Schedules section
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
                        Text('Daily reminders', style: TextStyle(color: p.text, fontWeight: FontWeight.w700, fontSize: 16)),
                      ],
                    ),
                    Text(
                      widget.reminders.isEmpty
                          ? '5m before + on-time'
                          : '${widget.reminders.length} active',
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _remTitleCtrl,
                  style: TextStyle(color: p.text, fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'e.g. Study DSA at 7:00 PM',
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
                    ActionChip(
                      avatar: Icon(Icons.schedule_rounded, size: 15, color: p.accent),
                      backgroundColor: p.surface2,
                      side: BorderSide(color: p.border),
                      label: Text(
                        _formatTimeOfDay(_remTime),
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final opt in [
                      (label: 'Every day', mask: _everydayMask),
                      (label: 'Weekdays', mask: _weekdaysMask),
                      (label: 'Once', mask: 0),
                    ]) ...[
                      ChoiceChip(
                        label: Text(
                          opt.label,
                          style: TextStyle(
                            color: _remRepeatMask == opt.mask ? Colors.white : p.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selected: _remRepeatMask == opt.mask,
                        selectedColor: p.accent,
                        backgroundColor: p.surface2,
                        side: BorderSide(color: _remRepeatMask == opt.mask ? p.accent : p.border),
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _remRepeatMask = opt.mask),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
                if (_remError.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(_remError, style: TextStyle(color: p.warning, fontSize: 12)),
                ],
                const SizedBox(height: 10),
                EmberHeroButton(
                  p: p,
                  height: 42,
                  label: 'Add reminder',
                  icon: Icons.add_alarm_rounded,
                  onPressed: _submitReminder,
                ),
                if (widget.reminders.isEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Add a daily reminder like "Study DSA" at 7:00 PM — you\'ll get reminded every day even when the app is closed.',
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  ...widget.reminders.map((r) {
                    final id = (r['id'] as num).toInt();
                    final title = (r['title'] ?? '').toString();
                    final eventAtMs = (r['eventAtMs'] as num).toInt();
                    final preMin = (r['preAlertMinutes'] as num?)?.toInt() ?? 5;
                    final repeatMask = (r['repeatDaysMask'] as num?)?.toInt() ?? 0;
                    final dueSent = r['dueAlertSent'] == true;
                    final cd = _formatReminderCountdown(eventAtMs, dueSent);
                    final repeatLabel = _formatRepeatLabel(repeatMask);
                    final sub = '${_formatReminderClockTime(eventAtMs)}  ·  $repeatLabel  ·  ${preMin > 0 ? '${preMin}m before' : 'At time'}';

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
        ],
      ),
    );
  }
}
