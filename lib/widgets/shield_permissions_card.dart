import 'package:flutter/material.dart';
import '../services/native_bridge.dart';
import '../theme/ember_theme.dart';

bool hasAllShieldPermissions(Map<String, bool> permissions) {
  return permissions['usageStats'] == true &&
      permissions['vpn'] == true &&
      permissions['accessibility'] == true &&
      permissions['overlay'] == true &&
      permissions['notifications'] == true &&
      permissions['battery'] == true;
}

class ShieldPermissionsCard extends StatelessWidget {
  final EmberPalette palette;
  final Map<String, bool> permissions;

  const ShieldPermissionsCard({
    super.key,
    required this.palette,
    required this.permissions,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final grantedCount = [
      permissions['usageStats'] == true,
      permissions['vpn'] == true,
      permissions['accessibility'] == true,
      permissions['overlay'] == true,
      permissions['notifications'] == true,
      permissions['battery'] == true,
    ].where((e) => e).length;

    return EmberCard(
      p: p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Android Shield Permissions',
                  style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 16),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (grantedCount == 6 ? p.success : p.warning).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$grantedCount/6 active',
                  style: TextStyle(
                    color: grantedCount == 6 ? p.success : p.warning,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Grant these once so background tracking, schedules, site DNS filter, and Study YouTube guard work cleanly.',
            style: TextStyle(color: p.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          ShieldPermissionRow(
            p: p,
            title: 'Usage Access',
            sub: 'Screen time & Top Apps tracking',
            granted: permissions['usageStats'] == true,
            onGrant: () => NativeBridge.requestPermission('usageStats'),
          ),
          ShieldPermissionRow(
            p: p,
            title: 'Site Blocker VPN',
            sub: 'System-wide StevenBlack DNS domain blocking',
            granted: permissions['vpn'] == true,
            onGrant: () => NativeBridge.requestPermission('vpn'),
          ),
          ShieldPermissionRow(
            p: p,
            title: 'Accessibility Guard',
            sub: 'Blocks distracting apps, schedules, browser tabs & Shorts',
            granted: permissions['accessibility'] == true,
            onGrant: () => NativeBridge.requestPermission('accessibility'),
          ),
          ShieldPermissionRow(
            p: p,
            title: 'Display Over Apps',
            sub: 'Floating timer bubble & Focus Shield',
            granted: permissions['overlay'] == true,
            onGrant: () => NativeBridge.requestPermission('overlay'),
          ),
          ShieldPermissionRow(
            p: p,
            title: 'Notifications',
            sub: 'Focus timer, completion & scheduled event reminder alerts',
            granted: permissions['notifications'] == true,
            onGrant: () => NativeBridge.requestPermission('notifications'),
          ),
          ShieldPermissionRow(
            p: p,
            title: 'Battery Unrestricted',
            sub: 'Prevents phone OS from killing blocking in background',
            granted: permissions['battery'] == true,
            onGrant: () => NativeBridge.requestPermission('battery'),
          ),
        ],
      ),
    );
  }
}

class ShieldPermissionRow extends StatelessWidget {
  final EmberPalette p;
  final String title;
  final String sub;
  final bool granted;
  final VoidCallback onGrant;

  const ShieldPermissionRow({
    super.key,
    required this.p,
    required this.title,
    required this.sub,
    required this.granted,
    required this.onGrant,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: granted ? p.success : p.warning, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: p.text, fontWeight: FontWeight.w600, fontSize: 13.5)),
                Text(sub, style: TextStyle(color: p.muted, fontSize: 11.5)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (granted)
            Text('Active', style: TextStyle(color: p.success, fontWeight: FontWeight.w600, fontSize: 12))
          else
            TextButton(
              onPressed: onGrant,
              child: Text('Grant', style: TextStyle(color: p.accent, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

Future<void> showStartupPermissionsSheet({
  required BuildContext context,
  required EmberPalette palette,
  required Map<String, bool> permissions,
  required VoidCallback onOpenSettings,
}) {
  final p = palette;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: SingleChildScrollView(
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
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        gradient: p.heroGradient,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(Icons.shield_outlined, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Set up Android Shield',
                            style: TextStyle(color: p.text, fontSize: 18, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Grant once to enable full blocking & tracking. Manage anytime in Settings.',
                            style: TextStyle(color: p.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ShieldPermissionRow(
                  p: p,
                  title: 'Usage Access',
                  sub: 'Screen time & Top Apps tracking',
                  granted: permissions['usageStats'] == true,
                  onGrant: () => NativeBridge.requestPermission('usageStats'),
                ),
                ShieldPermissionRow(
                  p: p,
                  title: 'Site Blocker VPN',
                  sub: 'System-wide DNS domain blocking',
                  granted: permissions['vpn'] == true,
                  onGrant: () => NativeBridge.requestPermission('vpn'),
                ),
                ShieldPermissionRow(
                  p: p,
                  title: 'Accessibility Guard',
                  sub: 'Blocks distracting apps, schedules & Shorts',
                  granted: permissions['accessibility'] == true,
                  onGrant: () => NativeBridge.requestPermission('accessibility'),
                ),
                ShieldPermissionRow(
                  p: p,
                  title: 'Display Over Apps',
                  sub: 'Floating timer bubble & Focus Shield',
                  granted: permissions['overlay'] == true,
                  onGrant: () => NativeBridge.requestPermission('overlay'),
                ),
                ShieldPermissionRow(
                  p: p,
                  title: 'Notifications',
                  sub: 'Timer & scheduled event reminder alerts',
                  granted: permissions['notifications'] == true,
                  onGrant: () => NativeBridge.requestPermission('notifications'),
                ),
                ShieldPermissionRow(
                  p: p,
                  title: 'Battery Unrestricted',
                  sub: 'Keeps schedules & Focus Mode alive in background',
                  granted: permissions['battery'] == true,
                  onGrant: () => NativeBridge.requestPermission('battery'),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.muted,
                          side: BorderSide(color: p.border),
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Later', style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: EmberHeroButton(
                        p: p,
                        height: 46,
                        label: 'Open in Settings',
                        onPressed: () {
                          Navigator.pop(ctx);
                          onOpenSettings();
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
