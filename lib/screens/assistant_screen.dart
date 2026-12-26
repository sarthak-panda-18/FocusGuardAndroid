import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/ember_theme.dart';

/// Dedicated Android Cloudflare Worker URL backed by your separate Groq account.
const String kAndroidAssistantWorkerUrl = 'https://focusguardandroid-ai.sarthakpanda-1202.workers.dev';

class _ChatMessage {
  final bool isUser;
  final String text;
  final String time;

  const _ChatMessage({
    required this.isUser,
    required this.text,
    required this.time,
  });
}

class AssistantScreen extends StatefulWidget {
  final EmberPalette palette;
  final Map<String, dynamic> summary;
  final Map<String, dynamic> appState;
  final VoidCallback? onOpenFocus;
  final VoidCallback? onRefreshState;
  final ValueChanged<int>? onNavigateTab;
  final ValueChanged<bool>? onSetDarkTheme;

  const AssistantScreen({
    super.key,
    required this.palette,
    required this.summary,
    required this.appState,
    this.onOpenFocus,
    this.onRefreshState,
    this.onNavigateTab,
    this.onSetDarkTheme,
  });

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final List<_ChatMessage> _messages = [];
  bool _sending = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _messages.add(_ChatMessage(
      isUser: false,
      time: _nowLabel(),
      text: 'FocusGuard AI is ready.\n\n'
          'Try asking:\n'
          '• "Today summary" or "Top apps"\n'
          '• "Start focus mode for 25 min"\n'
          '• "Start strict focus for 1 min"\n'
          '• "Pause focus" or "Stop focus"',
    ));
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _nowLabel() {
    final n = DateTime.now();
    final hr = n.hour % 12 == 0 ? 12 : n.hour % 12;
    final min = n.minute.toString().padLeft(2, '0');
    final ap = n.hour >= 12 ? 'PM' : 'AM';
    return '$hr:$min $ap';
  }

  String _fmtSeconds(int sec) {
    final s = sec.clamp(0, 1 << 30);
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    if (h > 0 && m > 0) return '${h}h ${m}m';
    if (h > 0) return '${h}h';
    return '${m}m';
  }

  String _appDisplayName(Map app) {
    final n = (app['name'] ?? app['label'] ?? app['appName'] ?? '').toString().trim();
    if (n.isNotEmpty) return n;
    final pkg = (app['packageName'] ?? 'App').toString();
    final parts = pkg.split('.');
    return parts.isNotEmpty ? parts.last : pkg;
  }

  /// Parses natural voice/chat Focus commands and executes them directly on Android!
  Future<String?> _tryExecuteAction(String prompt) async {
    final q = prompt.toLowerCase().trim();

    // Emergency break during Strict Mode
    if (RegExp(r'\b(emergency|urgent)\b.*\b(break|pause|exit|stop)\b').hasMatch(q)) {
      final ok = await NativeBridge.startEmergencyBreak();
      widget.onRefreshState?.call();
      if (ok) {
        return 'Emergency break started\n\nDuration: 5 minutes\nBlocking is paused temporarily and Strict Mode will resume automatically when the 5 minutes end.';
      }
      return 'Emergency break is only available once per active Strict Mode session.';
    }

    // Daily screen time limit command: "set daily limit to 4 hours" / "change limit to 240 min"
    if (RegExp(r'\b(set|change|update)\b.*\blimit\b').hasMatch(q)) {
      final m = RegExp(r'(\d+)\s*(h|hr|hrs|hour|hours|m|min|mins|minute|minutes)?').firstMatch(q);
      if (m != null) {
        final raw = int.tryParse(m.group(1) ?? '') ?? 6;
        final unit = (m.group(2) ?? 'h');
        final mins = (unit.startsWith('m') ? raw : raw * 60).clamp(30, 720);
        await NativeBridge.updateSettings({'daily_limit_minutes': mins});
        widget.onRefreshState?.call();
        final h = mins ~/ 60;
        final rem = mins % 60;
        final label = h > 0 && rem > 0 ? '${h}h ${rem}m' : (h > 0 ? '${h}h' : '${rem}m');
        return 'Daily screen time limit updated\n\nNew limit: $label per day';
      }
    }

    // Theme toggle: "turn on dark mode" / "switch to light theme"
    if (RegExp(r'\b(dark|light)\b.*\b(mode|theme)\b').hasMatch(q)) {
      final wantsDark = q.contains('dark');
      widget.onSetDarkTheme?.call(wantsDark);
      return wantsDark ? 'Switched to Dark Mode.' : 'Switched to Light Mode.';
    }

    // Navigation commands: "open dashboard/focus/schedules/settings"
    if (RegExp(r'\b(open|go to|show)\b').hasMatch(q)) {
      if (q.contains('dashboard') || q.contains('home')) {
        widget.onNavigateTab?.call(0);
        return 'Opening Dashboard.';
      }
      if (q.contains('focus')) {
        widget.onNavigateTab?.call(1);
        return 'Opening Focus Mode.';
      }
      if (q.contains('schedule') || q.contains('reminder')) {
        widget.onNavigateTab?.call(2);
        return 'Opening Schedules.';
      }
      if (q.contains('setting')) {
        widget.onNavigateTab?.call(4);
        return 'Opening Settings.';
      }
    }

    // Add reminder: "remind me to study dsa at 7 pm" / "add daily reminder gym at 6:30 am"
    if (RegExp(r'\b(remind|reminder)\b').hasMatch(q) && q.contains('at')) {
      final timeMatch = RegExp(r'\bat\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b').firstMatch(q);
      if (timeMatch != null) {
        var hr = int.tryParse(timeMatch.group(1) ?? '') ?? 19;
        final min = (int.tryParse(timeMatch.group(2) ?? '') ?? 0).clamp(0, 59);
        final ap = timeMatch.group(3);
        if (ap == 'pm' && hr < 12) hr += 12;
        if (ap == 'am' && hr == 12) hr = 0;
        final isDaily = q.contains('daily') || q.contains('every day') || q.contains('everyday');
        final now = DateTime.now();
        var target = DateTime(now.year, now.month, now.day, hr, min);
        if (target.isBefore(now)) target = target.add(const Duration(days: 1));
        var title = prompt
            .replaceAll(RegExp(r'^(remind me to|add (a )?(daily )?reminder (to |for )?)', caseSensitive: false), '')
            .replaceAll(RegExp(r'\s+at\s+\d{1,2}(:\d{2})?\s*(am|pm)?.*$', caseSensitive: false), '')
            .trim();
        if (title.isEmpty) title = 'Focus session';
        await NativeBridge.addReminder(
          title: title,
          eventAtMs: target.millisecondsSinceEpoch,
          preAlertMinutes: 5,
          repeatDaysMask: isDaily ? 127 : 0,
        );
        widget.onRefreshState?.call();
        return 'Reminder created\n\nTask: $title\nTime: ${hr.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}\nRepeat: ${isDaily ? 'Every day' : 'Once'}';
      }
    }

    // Stop focus
    if (RegExp(r'\b(stop|end|cancel|turn off|disable)\b.*\b(focus|session|timer)\b').hasMatch(q)) {
      final isActive = widget.appState['isActive'] == true;
      if (!isActive) return 'No Focus session is running right now.';
      final ok = await NativeBridge.stopFocus();
      widget.onRefreshState?.call();
      if (!ok) {
        return 'Strict Mode is active, so this Focus session cannot be stopped early.';
      }
      return 'Focus Mode stopped. Your timer is back to ready.';
    }

    // Pause focus
    if (RegExp(r'\b(pause|hold)\b.*\b(focus|session|timer)\b').hasMatch(q)) {
      final isActive = widget.appState['isActive'] == true;
      if (!isActive) return 'No Focus session is running right now.';
      final ok = await NativeBridge.pauseFocus();
      widget.onRefreshState?.call();
      if (!ok) {
        return 'Strict Mode is active, so this Focus session cannot be paused.';
      }
      return 'Focus Mode paused.';
    }

    // Resume focus
    if (RegExp(r'\bresume\b.*\b(focus|session|timer)\b').hasMatch(q)) {
      final ok = await NativeBridge.resumeFocus();
      widget.onRefreshState?.call();
      return ok ? 'Focus Mode resumed.' : 'No paused Focus session to resume.';
    }

    // Start focus / strict / pomodoro
    final wantsStart = RegExp(r'\b(start|begin|turn on|enable|activate|launch)\b').hasMatch(q) &&
        RegExp(r'\b(focus|strict|pomodoro|session|timer)\b').hasMatch(q);
    if (wantsStart) {
      final isStrict = q.contains('strict');
      final isPomo = q.contains('pomodoro');

      int minutes = 25;
      final wordNums = {
        'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5,
        'ten': 10, 'fifteen': 15, 'twenty': 20, 'twenty five': 25,
        'thirty': 30, 'forty five': 45, 'sixty': 60, 'ninety': 90,
      };
      final numMatch = RegExp(r'(\d+)\s*(h|hr|hrs|hour|hours|m|min|mins|minute|minutes)?').firstMatch(q);
      if (numMatch != null) {
        final raw = int.tryParse(numMatch.group(1) ?? '') ?? 25;
        final unit = (numMatch.group(2) ?? 'm');
        minutes = unit.startsWith('h') ? raw * 60 : raw;
      } else {
        for (final entry in wordNums.entries) {
          if (RegExp('\\b${entry.key}\\b').hasMatch(q)) {
            minutes = entry.value;
            break;
          }
        }
      }
      minutes = minutes.clamp(1, 720);

      await NativeBridge.startFocus({
        'minutes': minutes,
        'blockSocial': true,
        'blockAdult': true,
        'blockGambling': true,
        'blockApps': true,
        'strictMode': isStrict,
        'studyYouTubeOnly': false,
        'studyTopics': '',
        'pomodoroEnabled': isPomo,
        'pomodoroBreakMin': 5,
        'customDomains': '',
        'customApps': '',
      });
      widget.onRefreshState?.call();

      final modeLabel = isStrict
          ? 'Strict Mode (cannot be paused or stopped early)'
          : (isPomo ? 'Pomodoro Mode (with 5m breaks)' : 'Standard Focus Mode');
      return 'Focus Mode started\n\n'
          'Duration: $minutes minute${minutes == 1 ? '' : 's'}\n'
          'Mode: $modeLabel\n'
          'Blocking: Social, Adult, Gambling & distracting apps active.';
    }

    return null;
  }

  String _buildLocalReply(String prompt) {
    final q = prompt.toLowerCase();
    final todaySec = (widget.summary['todayTotalSeconds'] as num?)?.toInt() ?? 0;
    final limitMin = ((widget.appState['dailyLimitMinutes'] as num?)?.toInt() ?? 360).clamp(30, 720);
    final limitSec = limitMin * 60;
    final leftSec = limitSec - todaySec;
    final pct = ((todaySec / limitSec) * 100).round();
    final streak = (widget.appState['streakDays'] as num?)?.toInt() ?? 0;
    final unlocks = (widget.summary['unlockCount'] as num?)?.toInt() ?? 0;
    final topApps = ((widget.summary['topApps'] as List?) ?? [])
        .whereType<Map>()
        .take(5)
        .toList();

    if (q.contains('top') || q.contains('app')) {
      if (topApps.isEmpty) return 'No app usage recorded yet today. Use your phone for a minute and check back.';
      final lines = topApps.asMap().entries.map((e) {
        final name = _appDisplayName(e.value);
        final sec = (e.value['seconds'] as num?)?.toInt() ?? 0;
        return '${e.key + 1}. $name: ${_fmtSeconds(sec)}';
      }).join('\n');
      return 'Your top apps today\n\n$lines';
    }

    if (q.contains('limit') || q.contains('left') || q.contains('remaining')) {
      if (leftSec >= 0) {
        return 'Daily limit status\n\n'
            'Used: ${_fmtSeconds(todaySec)} ($pct%)\n'
            'Daily limit: ${_fmtSeconds(limitSec)}\n'
            'Remaining: ${_fmtSeconds(leftSec)}';
      }
      return 'Daily limit exceeded\n\n'
          'Used: ${_fmtSeconds(todaySec)} ($pct%)\n'
          'Over limit by: ${_fmtSeconds(-leftSec)}';
    }

    if (q.contains('streak') || q.contains('unlock')) {
      return 'Streak: $streak day${streak == 1 ? '' : 's'}\n'
          'Phone unlocks today: $unlocks';
    }

    if (q.contains('tip') || q.contains('help')) {
      return 'Quick focus tips\n\n'
          '• Keep your phone out of reach during 25 to 45 minute Focus sessions.\n'
          '• Lock distracting apps in a daily Schedule (for example 8:30 AM to 5:00 PM).\n'
          '• Turn on Strict Mode when you need zero early exits.';
    }

    final topName = topApps.isNotEmpty ? _appDisplayName(topApps.first) : 'None yet';
    return 'Today summary\n\n'
        'Screen time: ${_fmtSeconds(todaySec)} ($pct% of ${_fmtSeconds(limitSec)})\n'
        'Top app: $topName\n'
        'Unlocks: $unlocks\n'
        'Streak: $streak day${streak == 1 ? '' : 's'}';
  }

  Future<String> _queryWorker(String prompt) async {
    final url = kAndroidAssistantWorkerUrl.trim();
    if (url.isEmpty) return _buildLocalReply(prompt);

    final todaySec = (widget.summary['todayTotalSeconds'] as num?)?.toInt() ?? 0;
    final limitMin = ((widget.appState['dailyLimitMinutes'] as num?)?.toInt() ?? 360).clamp(30, 720);
    final topApps = ((widget.summary['topApps'] as List?) ?? [])
        .whereType<Map>()
        .take(5)
        .map((a) => '${_appDisplayName(a)}: ${_fmtSeconds((a['seconds'] as num?)?.toInt() ?? 0)}')
        .join(', ');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'messages': [
          {
            'role': 'system',
            'content':
                'You are FocusGuard AI inside the Android app. Reply in clean plain structured text. '
                'Do not use markdown asterisks, underscores, hashtags, or horizontal divider lines (---). '
                'Never claim you started or stopped Focus Mode unless confirmed by the app. '
                'User stats today: screen time ${_fmtSeconds(todaySec)}, daily limit ${_fmtSeconds(limitMin * 60)}, top apps: $topApps.',
          },
          {'role': 'user', 'content': prompt},
        ],
      }));
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final json = jsonDecode(body);
        if (json is Map && json['reply'] is String && (json['reply'] as String).trim().isNotEmpty) {
          final reply = (json['reply'] as String).trim();
          final estTokens = ((prompt.length + reply.length) / 4).ceil() + 60;
          NativeBridge.recordAiUsage(estTokens);
          return _cleanFormatting(reply);
        }
      }
      return _buildLocalReply(prompt);
    } catch (_) {
      return _buildLocalReply(prompt);
    } finally {
      client.close();
    }
  }

  /// Strips raw markdown noise (*, _, ###, ---) so every reply looks clean and structured.
  String _cleanFormatting(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final out = <String>[];
    for (var line in lines) {
      final trimmed = line.trim();
      if (RegExp(r'^[-_=]{3,}$').hasMatch(trimmed)) continue;
      line = line.replaceAll(RegExp(r'^#{1,6}\s+'), '');
      line = line.replaceAll(RegExp(r'^[-*]\s+'), '• ');
      line = line.replaceAll('**', '');
      line = line.replaceAll('__', '');
      line = line.replaceAll('`', '');
      out.add(line);
    }
    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _inputCtrl.text).trim();
    if (text.isEmpty || _sending) return;
    if (preset == null) _inputCtrl.clear();

    setState(() {
      _messages.add(_ChatMessage(isUser: true, text: text, time: _nowLabel()));
      _sending = true;
    });
    _scrollToBottom();

    // 1. First execute real FocusGuard actions locally (never hallucinate!)
    final actionReply = await _tryExecuteAction(text);
    final reply = actionReply ?? await _queryWorker(text);

    if (!mounted) return;
    setState(() {
      _messages.add(_ChatMessage(isUser: false, text: reply, time: _nowLabel()));
      _sending = false;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Widget _buildStructuredMessage(String text, bool isUser, EmberPalette p) {
    final baseColor = isUser ? Colors.white : p.text;
    final mutedColor = isUser ? Colors.white70 : p.muted;
    final lines = text.split('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: lines.map((line) {
        final t = line.trim();
        if (t.isEmpty) return const SizedBox(height: 6);
        final colonIdx = t.indexOf(':');
        final isKeyVal = !isUser &&
            colonIdx > 0 &&
            colonIdx < 24 &&
            !t.startsWith('http') &&
            !t.startsWith('•') &&
            !RegExp(r'^\d+\.').hasMatch(t);

        if (isKeyVal) {
          final key = t.substring(0, colonIdx + 1);
          final val = t.substring(colonIdx + 1).trim();
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 1.5),
            child: RichText(
              text: TextSpan(
                style: TextStyle(color: baseColor, fontSize: 13.5, height: 1.38),
                children: [
                  TextSpan(text: '$key ', style: TextStyle(fontWeight: FontWeight.w700, color: mutedColor)),
                  TextSpan(text: val),
                ],
              ),
            ),
          );
        }

        final isList = t.startsWith('•') || RegExp(r'^\d+\.').hasMatch(t);
        return Padding(
          padding: EdgeInsets.only(top: 1.5, bottom: 1.5, left: isList ? 4 : 0),
          child: Text(
            t,
            style: TextStyle(color: baseColor, fontSize: 13.5, height: 1.4),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = widget.palette;
    final quickPrompts = [
      'Today summary',
      'Top apps',
      'Start 25m focus',
      'Limit left',
    ];

    return EmberResponsiveFrame(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: EmberCard(
              p: p,
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: p.heroGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Focus Assistant', style: TextStyle(color: p.text, fontSize: 15.5, fontWeight: FontWeight.w700)),
                        Text('Ready to help', style: TextStyle(color: p.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                  if (_messages.length > 1)
                    TextButton(
                      onPressed: () => setState(() => _messages.removeRange(1, _messages.length)),
                      child: Text('Clear', style: TextStyle(color: p.muted, fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
            child: Row(
              children: quickPrompts
                  .map((q) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          backgroundColor: p.surface,
                          side: BorderSide(color: p.border),
                          label: Text(q, style: TextStyle(color: p.text, fontSize: 12, fontWeight: FontWeight.w600)),
                          onPressed: () => _send(q),
                        ),
                      ))
                  .toList(),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              itemCount: _messages.length + (_sending ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (i == _messages.length) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: p.border),
                      ),
                      child: Text('Thinking...', style: TextStyle(color: p.muted, fontSize: 13)),
                    ),
                  );
                }
                final m = _messages[i];
                return Align(
                  alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 310),
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      gradient: m.isUser ? p.heroGradient : null,
                      color: m.isUser ? null : p.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: m.isUser ? p.heroBorder : p.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildStructuredMessage(m.text, m.isUser, p),
                        const SizedBox(height: 4),
                        Text(
                          m.time,
                          style: TextStyle(
                            color: m.isUser ? Colors.white70 : p.muted,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    style: TextStyle(color: p.text, fontSize: 14),
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Ask or say "Start 25m focus"...',
                      hintStyle: TextStyle(color: p.muted),
                      filled: true,
                      fillColor: p.surface,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: p.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: p.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: p.accent),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _sending ? null : _send,
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: p.heroGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
