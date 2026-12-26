import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/ember_theme.dart';

/// Replace with your dedicated Android Cloudflare Worker URL once deployed
/// (backed by your separate Groq account API key). While empty, the Assistant
/// automatically runs in private offline Local Coach mode using live phone stats.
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

  const AssistantScreen({
    super.key,
    required this.palette,
    required this.summary,
    required this.appState,
    this.onOpenFocus,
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
    final online = kAndroidAssistantWorkerUrl.trim().isNotEmpty;
    _messages.add(_ChatMessage(
      isUser: false,
      time: _nowLabel(),
      text: online
          ? 'FocusGuard AI is ready! Ask about your screen time, top apps, daily limit, or focus tips.'
          : 'Focus Coach is running offline on your device.\n\n'
            'Ask things like:\n'
            '• "How much screen time today?"\n'
            '• "What are my top apps?"\n'
            '• "How much limit is left?"\n'
            '• "Give me focus tips"\n\n'
            '(Connect your Android Cloudflare Worker URL later for live Groq AI.)',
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
      if (topApps.isEmpty) return 'No app usage recorded yet today. Use your phone for a minute and check back!';
      final lines = topApps.asMap().entries.map((e) {
        final name = (e.value['appName'] ?? e.value['packageName'] ?? 'App').toString();
        final sec = (e.value['seconds'] as num?)?.toInt() ?? 0;
        return '${e.key + 1}. $name — ${_fmtSeconds(sec)}';
      }).join('\n');
      return 'Your top apps today:\n$lines';
    }

    if (q.contains('limit') || q.contains('left') || q.contains('remaining')) {
      if (leftSec >= 0) {
        return 'You\'ve used ${_fmtSeconds(todaySec)} ($pct%) of your ${_fmtSeconds(limitSec)} daily limit.\n'
            'Remaining today: ${_fmtSeconds(leftSec)}.';
      }
      return 'You\'re ${_fmtSeconds(-leftSec)} over your ${_fmtSeconds(limitSec)} daily limit ($pct% used).\n'
          'Starting a Focus session can help you wind down.';
    }

    if (q.contains('streak') || q.contains('unlock')) {
      return 'Current streak: $streak day${streak == 1 ? '' : 's'}.\n'
          'Phone unlocks today: $unlocks.';
    }

    if (q.contains('tip') || q.contains('focus') || q.contains('help')) {
      return 'Quick focus tips:\n'
          '• Keep phone out of reach during 25–45m Focus sessions.\n'
          '• Lock distracting apps in a daily Schedule (e.g. 8:30 AM – 5:00 PM).\n'
          '• Enable Strict Mode when you really need zero exits.';
    }

    return 'Today\'s summary:\n'
        '• Screen time: ${_fmtSeconds(todaySec)} ($pct% of ${_fmtSeconds(limitSec)})\n'
        '• Unlocks: $unlocks\n'
        '• Streak: $streak day${streak == 1 ? '' : 's'}\n'
        '• Top app: ${topApps.isNotEmpty ? (topApps.first['appName'] ?? 'App') : 'None yet'}';
  }

  Future<String> _queryWorker(String prompt) async {
    final url = kAndroidAssistantWorkerUrl.trim();
    if (url.isEmpty) return _buildLocalReply(prompt);

    final todaySec = (widget.summary['todayTotalSeconds'] as num?)?.toInt() ?? 0;
    final limitMin = ((widget.appState['dailyLimitMinutes'] as num?)?.toInt() ?? 360).clamp(30, 720);
    final topApps = ((widget.summary['topApps'] as List?) ?? [])
        .whereType<Map>()
        .take(5)
        .map((a) => '${a['appName'] ?? 'App'}: ${_fmtSeconds((a['seconds'] as num?)?.toInt() ?? 0)}')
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
                'You are FocusGuard AI inside the Android app. Be concise and helpful. '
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
          return reply;
        }
      }
      return _buildLocalReply(prompt);
    } catch (_) {
      return _buildLocalReply(prompt);
    } finally {
      client.close();
    }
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

    final reply = await _queryWorker(text);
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = widget.palette;
    final online = kAndroidAssistantWorkerUrl.trim().isNotEmpty;
    final quickPrompts = [
      'Today summary',
      'Top apps',
      'Limit left',
      'Focus tips',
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
                        Text(
                          online ? 'Connected to Android AI Worker' : 'Offline Coach · Ready for Android AI key',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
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
                        Text(
                          m.text,
                          style: TextStyle(
                            color: m.isUser ? Colors.white : p.text,
                            fontSize: 13.5,
                            height: 1.4,
                          ),
                        ),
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
                      hintText: 'Ask about your screen time...',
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
