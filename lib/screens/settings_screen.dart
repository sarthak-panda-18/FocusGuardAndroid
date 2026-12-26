import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/ember_theme.dart';
import '../widgets/shield_permissions_card.dart';

class SettingsScreen extends StatefulWidget {
  final EmberPalette palette;
  final Map<String, dynamic> state;
  final Map<String, bool> permissions;
  final VoidCallback onRefreshState;
  final VoidCallback? onOpenSignup;
  final VoidCallback? onOpenDailyLimit;

  const SettingsScreen({
    super.key,
    required this.palette,
    required this.state,
    required this.permissions,
    required this.onRefreshState,
    this.onOpenSignup,
    this.onOpenDailyLimit,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _nameCtrl;
  bool _hydrated = false;
  Map<String, int> _aiUsage = const {'requestsToday': 0, 'requestsMonth': 0, 'tokensMonth': 0};

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _sync();
    _loadAiUsage();
  }

  Future<void> _loadAiUsage() async {
    try {
      final u = await NativeBridge.getAiUsage();
      if (mounted) setState(() => _aiUsage = u);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_hydrated && widget.state.isNotEmpty) {
      _sync();
    }
  }

  void _sync() {
    if (widget.state.isEmpty) return;
    _hydrated = true;
    _nameCtrl.text = (widget.state['userName'] ?? '').toString();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _update(String key, dynamic val) async {
    await NativeBridge.updateSettings({key: val});
    widget.onRefreshState();
  }

  Future<void> _toggleFloatingBubble(BuildContext context, bool val) async {
    if (val && widget.permissions['overlay'] != true) {
      await NativeBridge.requestPermission('overlay');
      return;
    }
    await _update('floating_bubble', val);
  }

  Future<void> _exportCsv(BuildContext context) async {
    final path = await NativeBridge.exportCsv();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(path.isNotEmpty ? 'Saved CSV to $path' : 'Could not export CSV right now.'),
        backgroundColor: widget.palette.surface2,
      ),
    );
  }

  Future<void> _clearHistory(BuildContext context) async {
    final p = widget.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('Clear tracked history?', style: TextStyle(color: p.text)),
        content: Text(
          'This removes locally stored phone unlocks, website visit logs, and completed focus session history from Focus-Guard.',
          style: TextStyle(color: p.muted),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: p.muted))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Clear', style: TextStyle(color: p.warning))),
        ],
      ),
    );
    if (confirmed == true) {
      await NativeBridge.clearHistory();
      widget.onRefreshState();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: const Text('Local history cleared.'), backgroundColor: p.surface2),
        );
      }
    }
  }

  void _showPrivacyDialog(BuildContext context) {
    final p = widget.palette;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        title: Text('Focus-Guard Privacy Policy', style: TextStyle(color: p.text, fontWeight: FontWeight.w700)),
        content: SingleChildScrollView(
          child: Text(
            'Focus-Guard keeps all usage analytics, phone unlock counts, scheduled reminders, app focus settings, and blocklists strictly on your Android device inside local storage (focusguard.db).\n\n'
            '• Zero accounts, ads, or cloud tracking.\n'
            '• Zero Accessibility permission: Focus-Guard never reads your screen content, so UPI & banking apps (Paytm, PhonePe, GPay) work without restriction.\n'
            '• VpnService filters DNS locally on-device without forwarding personal traffic through remote VPN servers.\n'
            '• Remote host lists are downloaded read-only from open-source StevenBlack/hosts when you click Update blocklists.',
            style: TextStyle(color: p.muted, fontSize: 13.5, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Close', style: TextStyle(color: p.accent, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final darkTheme = widget.state['darkTheme'] == true;
    final preloaderSound = widget.state['preloaderSound'] != false;
    final floatingBubble = widget.state['floatingBubble'] == true;

    return EmberResponsiveFrame(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
        children: [
          // Profile Greeting Name + Local Account Card
          EmberCard(
            p: p,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Your greeting profile', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                    ),
                    if (widget.onOpenSignup != null && widget.state['accountCreated'] != true)
                      TextButton(
                        onPressed: widget.onOpenSignup,
                        child: Text(
                          'Sign up',
                          style: TextStyle(color: p.accent, fontWeight: FontWeight.w700, fontSize: 12.5),
                        ),
                      ),
                  ],
                ),
                if ((widget.state['accountEmail'] ?? '').toString().isNotEmpty) ...[
                  Text(
                    widget.state['accountEmail'].toString(),
                    style: TextStyle(color: p.accent, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                ],
                Text('Shown on the Dashboard welcome greeting ("Good Morning, Name").', style: TextStyle(color: p.muted, fontSize: 12)),
                const SizedBox(height: 10),
                TextField(
                  controller: _nameCtrl,
                  style: TextStyle(color: p.text, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Enter your name (optional)...',
                    hintStyle: TextStyle(color: p.muted.withValues(alpha: 0.65), fontSize: 13.5),
                    filled: true,
                    fillColor: p.surface2,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
                  ),
                  onChanged: (v) => NativeBridge.updateSettings({'user_name': v.trim()}),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          EmberCard(
            p: p,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Appearance & Startup', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: p.accent,
                  title: Text('Espresso Dark Theme', style: TextStyle(color: p.text, fontSize: 14.5, fontWeight: FontWeight.w600)),
                  subtitle: Text('Switch between warm cream light and deep espresso dark theme', style: TextStyle(color: p.muted, fontSize: 12)),
                  value: darkTheme,
                  onChanged: (v) => _update('dark_theme', v),
                ),
                const Divider(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: p.accent,
                  title: Text('Preloader Intro Audio', style: TextStyle(color: p.text, fontSize: 14.5, fontWeight: FontWeight.w600)),
                  subtitle: Text('Play the Focus-Guard intro chime when launching the app', style: TextStyle(color: p.muted, fontSize: 12)),
                  value: preloaderSound,
                  onChanged: (v) => _update('preloader_sound', v),
                ),
                const Divider(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: p.accent,
                  title: Text('Floating Mini Timer Bubble', style: TextStyle(color: p.text, fontSize: 14.5, fontWeight: FontWeight.w600)),
                  subtitle: Text('Show draggable countdown pill over apps during Focus Mode', style: TextStyle(color: p.muted, fontSize: 12)),
                  value: floatingBubble,
                  onChanged: (v) => _toggleFloatingBubble(context, v),
                ),
                const Divider(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: widget.onOpenDailyLimit,
                  title: Text('Daily Screen Time Limit', style: TextStyle(color: p.text, fontSize: 14.5, fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    () {
                      final m = ((widget.state['dailyLimitMinutes'] as num?)?.toInt() ?? 360).clamp(30, 720);
                      final h = m ~/ 60;
                      final rem = m % 60;
                      return rem > 0 ? '${h}h ${rem}m allowed per day' : '${h}h allowed per day';
                    }(),
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Tap to adjust', style: TextStyle(color: p.accent, fontSize: 11.5, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, color: p.accent, size: 18),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Android Shield Permissions (moved from Focus Mode to Settings only)
          ShieldPermissionsCard(
            palette: p,
            permissions: widget.permissions,
          ),
          const SizedBox(height: 14),

          // Focus Assistant Local AI Usage Counters (matching Windows)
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
                          Text('Focus Assistant', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                          const SizedBox(height: 2),
                          Text('Built-in AI chat ready with zero API key setup. Falls back offline when needed.', style: TextStyle(color: p.muted, fontSize: 12)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.success.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text('● Ready', style: TextStyle(color: p.success, fontSize: 11.5, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${_aiUsage['requestsToday'] ?? 0}', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text('Today', style: TextStyle(color: p.muted, fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${_aiUsage['requestsMonth'] ?? 0}', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text('This month', style: TextStyle(color: p.muted, fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surface2,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${_aiUsage['tokensMonth'] ?? 0}', style: TextStyle(color: p.text, fontSize: 20, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text('Est. tokens', style: TextStyle(color: p.muted, fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text('Usage is tracked locally on this phone.', style: TextStyle(color: p.muted, fontSize: 11.5)),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.text,
                        side: BorderSide(color: p.border),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () async {
                        await NativeBridge.resetAiUsage();
                        await _loadAiUsage();
                      },
                      child: const Text('Reset counters', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          EmberCard(
            p: p,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Data & Privacy', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                const SizedBox(height: 4),
                Text('All usage stats and reminders stay locally on your phone inside SQLite.', style: TextStyle(color: p.muted, fontSize: 12)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.text,
                          backgroundColor: p.surface2,
                          side: BorderSide(color: p.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => _exportCsv(context),
                        icon: Icon(Icons.download_rounded, color: p.accent, size: 18),
                        label: const Text('Export CSV'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.warning,
                          backgroundColor: p.surface2,
                          side: BorderSide(color: p.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => _clearHistory(context),
                        icon: Icon(Icons.delete_outline_rounded, color: p.warning, size: 18),
                        label: const Text('Clear Data'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.privacy_tip_outlined, color: p.accent),
                  title: Text('Privacy Policy', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14)),
                  trailing: Icon(Icons.chevron_right, color: p.muted),
                  onTap: () => _showPrivacyDialog(context),
                ),
                const Divider(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.battery_saver_rounded, color: widget.permissions['battery'] == true ? p.success : p.warning),
                  title: Text('Background Battery Protection', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text(
                    widget.permissions['battery'] == true ? 'Unrestricted background enforcement active' : 'Tap to exempt Focus-Guard from OEM battery killer',
                    style: TextStyle(color: p.muted, fontSize: 12),
                  ),
                  trailing: Icon(Icons.chevron_right, color: p.muted),
                  onTap: () => NativeBridge.requestPermission('battery'),
                ),
                const Divider(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.desktop_windows_rounded, color: p.accent),
                  title: Text('Focus-Guard for Windows', style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 14)),
                  subtitle: Text('Available on Microsoft Store', style: TextStyle(color: p.muted, fontSize: 12)),
                  trailing: Icon(Icons.open_in_new_rounded, color: p.muted, size: 18),
                  onTap: () => NativeBridge.openStoreUrl('https://apps.microsoft.com/detail/9NT95FD2SQLJ'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Updates & Release Notes (v1.1.1.0 only)
          EmberCard(
            p: p,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("What's new in the latest version", style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.subtle,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text('v1.1.1.0', style: TextStyle(color: p.accent, fontWeight: FontWeight.w700, fontSize: 13.5)),
                          Text(
                            'App Schedules, Warm Sand UI & Event Reminders',
                            style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 13.5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...[
                        '• Recurring app schedules: block selected apps automatically during time windows like 8:30 AM – 5:00 PM on weekdays, even when Focus Mode is off.',
                        '• Warm Sand & Forest Green redesign: calm, low-strain light default with Deep Pine Forest dark mode and emerald accents across every screen.',
                        '• Scheduled event reminders: set tasks with 5m+ pre-alerts and exact-time notifications even when FocusGuard is minimized.',
                        '• Multi-field Study-Only YouTube: select multiple academic streams together and pick subjects seamlessly.',
                      ].map(
                        (line) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(line, style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.4)),
                        ),
                      ),
                    ],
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
