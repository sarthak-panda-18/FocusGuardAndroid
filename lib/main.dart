import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screens/assistant_screen.dart';
import 'screens/atelier_signup_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/focus_screen.dart';
import 'screens/onboarding_flashcards_screen.dart';
import 'screens/schedules_screen.dart';
import 'screens/settings_screen.dart';
import 'services/native_bridge.dart';
import 'theme/ember_theme.dart';
import 'widgets/ember_preloader.dart';
import 'widgets/shield_permissions_card.dart';
import 'widgets/snow_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  runApp(const FocusGuardApp());
}

class FocusGuardApp extends StatefulWidget {
  const FocusGuardApp({super.key});

  @override
  State<FocusGuardApp> createState() => _FocusGuardAppState();
}

class _FocusGuardAppState extends State<FocusGuardApp> with WidgetsBindingObserver {
  int _tabIndex = 0;
  bool _showPreloader = true;
  bool _showOnboarding = false;
  bool _showSignup = false;
  bool _preloaderSound = true;
  bool _snowEnabled = true;
  int _dailyLimitTrigger = 0;

  Map<String, dynamic> _state = {};
  Map<String, dynamic> _summary = {};
  Map<String, bool> _permissions = {};
  List<Map<String, dynamic>> _reminders = [];
  List<Map<String, dynamic>> _schedules = [];
  final ValueNotifier<Map<String, dynamic>?> _liveTickNotifier = ValueNotifier(null);
  final ValueNotifier<double> _pageProgress = ValueNotifier(0.0);
  final PageController _pageCtrl = PageController();
  bool _checkedStartupPermissions = false;
  int _selectedDayOffset = 6;
  String? _selectedDateKey;
  int _liveCounter = 0;
  Timer? _uiTickTimer;
  StreamSubscription<Map<String, dynamic>>? _tickSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageCtrl.addListener(_onPageScroll);
    _initData();
    _tickSub = NativeBridge.timerStream().listen((tick) {
      if (!mounted) return;
      _liveTickNotifier.value = tick;
    });
    _uiTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _tabIndex != 0) return;
      _liveCounter++;
      final isViewingToday = _selectedDayOffset == 6 && _selectedDateKey == null;
      if (isViewingToday && _summary['hasUsagePermission'] == true) {
        if (_liveCounter % 5 == 0) {
          _refreshTodaySummaryQuietly();
        } else {
          _bumpLiveSecondLocally();
        }
      }
      if (_liveCounter % 15 == 0) {
        NativeBridge.checkRemindersNow().then((_) => _refreshRemindersQuietly());
      }
    });
  }

  void _onPageScroll() {
    if (!_pageCtrl.hasClients) return;
    final page = _pageCtrl.page;
    if (page != null && (page - _pageProgress.value).abs() > 0.001) {
      _pageProgress.value = page.clamp(0.0, 4.0);
    }
  }

  void _maybeShowStartupPermissions(BuildContext ctx) {
    if (_checkedStartupPermissions || !mounted) return;
    _checkedStartupPermissions = true;
    if (!hasAllShieldPermissions(_permissions)) {
      final isDark = _state['darkTheme'] == true;
      final p = isDark ? EmberPalette.dark : EmberPalette.light;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showStartupPermissionsSheet(
          context: ctx,
          palette: p,
          permissions: _permissions,
          onOpenSettings: () => _selectTab(4),
        );
      });
    }
  }

  void _bumpLiveSecondLocally() {
    if (!mounted || _summary.isEmpty) return;
    setState(() {
      final selSec = ((_summary['selectedTotalSeconds'] as num?)?.toInt() ?? 0) + 1;
      final todaySec = ((_summary['todayTotalSeconds'] as num?)?.toInt() ?? 0) + 1;
      _summary['selectedTotalSeconds'] = selSec;
      _summary['todayTotalSeconds'] = todaySec;

      final daily = _summary['dailySeconds'];
      if (daily is List && daily.length == 7) {
        daily[6] = ((daily[6] as num?)?.toInt() ?? 0) + 1;
      }
      final apps = _summary['topApps'];
      if (apps is List) {
        for (final item in apps) {
          if (item is Map && item['packageName'] == 'com.sarthakpanda.focusguard') {
            item['seconds'] = ((item['seconds'] as num?)?.toInt() ?? 0) + 1;
            break;
          }
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadAll();
    }
  }

  Future<void> _initData() async {
    await _loadAll();
    if (mounted) {
      setState(() {
        _preloaderSound = _state['preloaderSound'] != false;
        _showOnboarding = _state['onboardingDone'] != true;
        _showSignup = false; // Skip login/signup page on startup for instant access
      });
    }
  }

  Future<void> _loadAll() async {
    final results = await Future.wait([
      NativeBridge.getState(),
      NativeBridge.getDashboardSummary(dayOffset: _selectedDayOffset, dateKey: _selectedDateKey),
      NativeBridge.getPermissionsStatus(),
      NativeBridge.getReminders(),
      NativeBridge.getSchedules(),
    ]);
    if (!mounted) return;
    setState(() {
      _state = results[0] as Map<String, dynamic>;
      _summary = results[1] as Map<String, dynamic>;
      _permissions = results[2] as Map<String, bool>;
      _reminders = results[3] as List<Map<String, dynamic>>;
      _schedules = results[4] as List<Map<String, dynamic>>;
    });
  }

  Future<void> _refreshTodaySummaryQuietly() async {
    try {
      final summary = await NativeBridge.getDashboardSummary(dayOffset: 6);
      if (!mounted || _selectedDayOffset != 6 || _selectedDateKey != null) return;
      setState(() => _summary = summary);
    } catch (_) {}
  }

  Future<void> _refreshRemindersQuietly() async {
    try {
      final list = await NativeBridge.getReminders();
      if (!mounted) return;
      setState(() => _reminders = list);
    } catch (_) {}
  }

  Future<void> _selectDay(int offset) async {
    setState(() {
      _selectedDayOffset = offset;
      _selectedDateKey = null;
    });
    final summary = await NativeBridge.getDashboardSummary(dayOffset: offset);
    if (!mounted) return;
    setState(() => _summary = summary);
  }

  Future<void> _selectDateKey(String? dateKey) async {
    setState(() => _selectedDateKey = dateKey);
    final summary = await NativeBridge.getDashboardSummary(
      dayOffset: _selectedDayOffset,
      dateKey: dateKey,
    );
    if (!mounted) return;
    setState(() {
      _summary = summary;
      final offset = (summary['selectedDayOffset'] as num?)?.toInt();
      if (offset != null && dateKey == null) _selectedDayOffset = offset;
    });
  }

  Future<void> _toggleTheme() async {
    final nextDark = _state['darkTheme'] != true;
    await NativeBridge.updateSettings({'dark_theme': nextDark});
    await _loadAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageCtrl.removeListener(_onPageScroll);
    _pageProgress.dispose();
    _uiTickTimer?.cancel();
    _tickSub?.cancel();
    _liveTickNotifier.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  void _selectTab(int next) {
    if (next == _tabIndex) return;
    setState(() => _tabIndex = next);
    _pageCtrl.animateToPage(
      next,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = _state['darkTheme'] == true;
    final p = isDark ? EmberPalette.dark : EmberPalette.light;
    final pageTitles = ['Dashboard', 'Focus Mode', 'Schedules', 'Assistant', 'Settings'];

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Focus-Guard',
      theme: ThemeData(
        brightness: isDark ? Brightness.dark : Brightness.light,
        scaffoldBackgroundColor: p.bg,
        useMaterial3: true,
        colorScheme: isDark
            ? ColorScheme.dark(primary: p.accent, surface: p.surface)
            : ColorScheme.light(primary: p.accent, surface: p.surface),
      ),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.15),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: p.bg,
          body: Stack(
            children: [
              Positioned.fill(child: EmberBackdropTexture(p: p)),
              SafeArea(
                child: Column(
                  children: [
                    // Ember Top Header (centered for tablets + phones)
                    EmberResponsiveFrame(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 16, 8),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.asset('assets/images/app_icon.png', width: 32, height: 32),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: (child, anim) => FadeTransition(
                                  opacity: anim,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.22),
                                      end: Offset.zero,
                                    ).animate(anim),
                                    child: child,
                                  ),
                                ),
                                layoutBuilder: (currentChild, previousChildren) => Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [...previousChildren, ?currentChild],
                                ),
                                child: Text(
                                  pageTitles[_tabIndex],
                                  key: ValueKey(pageTitles[_tabIndex]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.text,
                                    fontSize: 22,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                              ),
                            ),
                            ValueListenableBuilder<Map<String, dynamic>?>(
                              valueListenable: _liveTickNotifier,
                              builder: (_, tick, _) {
                                final isFocusActive = (tick?['isActive'] ?? _state['isActive']) == true;
                                final isFocusPaused = (tick?['isPaused'] ?? _state['isPaused']) == true;
                                final hasActiveSchedule = _state['hasActiveSchedule'] == true ||
                                    _schedules.any((s) => s['activeNow'] == true);
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: p.surface,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      LivePulseDot(
                                        size: 8,
                                        color: isFocusActive
                                            ? (isFocusPaused ? p.warning : p.success)
                                            : (hasActiveSchedule ? p.success : p.accent),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        isFocusActive
                                            ? (isFocusPaused ? 'Paused' : 'Focus On')
                                            : (hasActiveSchedule ? 'Schedule On' : 'Tracking'),
                                        style: TextStyle(color: p.text, fontSize: 12, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => setState(() => _snowEnabled = !_snowEnabled),
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: p.border),
                                ),
                                child: Icon(
                                  Icons.ac_unit_rounded,
                                  color: p.text.withValues(alpha: _snowEnabled ? 0.92 : 0.36),
                                  size: 18,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: _toggleTheme,
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: p.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: p.border),
                                ),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  transitionBuilder: (child, anim) => RotationTransition(
                                    turns: Tween<double>(begin: 0.75, end: 1.0).animate(anim),
                                    child: FadeTransition(opacity: anim, child: child),
                                  ),
                                  child: Icon(
                                    isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                                    key: ValueKey(isDark),
                                    color: p.accent,
                                    size: 19,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Pure GPU-translated PageView (zero saveLayer / zero Opacity offscreen allocation = true 120fps)
                    Expanded(
                      child: PageView(
                        controller: _pageCtrl,
                        physics: const PageScrollPhysics(parent: ClampingScrollPhysics()),
                        onPageChanged: (idx) {
                          if (_tabIndex != idx) setState(() => _tabIndex = idx);
                        },
                        children: [
                          RepaintBoundary(
                            child: DashboardScreen(
                              palette: p,
                              summary: _summary,
                              appState: _state,
                              selectedDayOffset: _selectedDayOffset,
                              selectedDateKey: _selectedDateKey,
                              onSelectDay: _selectDay,
                              onSelectDateKey: _selectDateKey,
                              onRefresh: _loadAll,
                              onOpenFocus: () => _selectTab(1),
                              onOpenSchedules: () => _selectTab(2),
                              openDailyLimitTrigger: _dailyLimitTrigger,
                            ),
                          ),
                          RepaintBoundary(
                            child: FocusScreen(
                              palette: p,
                              state: _state,
                              liveTickListenable: _liveTickNotifier,
                              permissions: _permissions,
                              onResetFocusTick: (baseMinutes) {
                                final baseSec = baseMinutes * 60;
                                _liveTickNotifier.value = {
                                  'isActive': false,
                                  'isPaused': false,
                                  'isBreakPhase': false,
                                  'remainingSeconds': baseSec,
                                  'totalSeconds': baseSec,
                                  'streakDays': _state['streakDays'] ?? 0,
                                  'completedCount': _state['completedCount'] ?? 0,
                                };
                                if (mounted) {
                                  setState(() {
                                    _state['isActive'] = false;
                                    _state['isPaused'] = false;
                                    _state['endTimeMs'] = 0;
                                    _state['pausedRemainingSeconds'] = 0;
                                    _state['totalSeconds'] = baseSec;
                                  });
                                }
                              },
                              onRefreshState: _loadAll,
                            ),
                          ),
                          RepaintBoundary(
                            child: SchedulesScreen(
                              palette: p,
                              schedules: _schedules,
                              reminders: _reminders,
                              permissions: _permissions,
                              onSchedulesChanged: (updated) {
                                if (mounted) setState(() => _schedules = updated);
                              },
                              onRemindersChanged: (updated) {
                                if (mounted) setState(() => _reminders = updated);
                              },
                              onRefreshState: _loadAll,
                            ),
                          ),
                          RepaintBoundary(
                            child: AssistantScreen(
                              palette: p,
                              summary: _summary,
                              appState: _state,
                              onOpenFocus: () => _selectTab(1),
                              onRefreshState: _loadAll,
                              onNavigateTab: _selectTab,
                              onSetDarkTheme: (dark) async {
                                await NativeBridge.updateSettings({'dark_theme': dark});
                                if (mounted) {
                                  setState(() => _state['darkTheme'] = dark);
                                }
                              },
                            ),
                          ),
                          RepaintBoundary(
                            child: SettingsScreen(
                              palette: p,
                              state: _state,
                              permissions: _permissions,
                              onRefreshState: _loadAll,
                              onOpenSignup: () => setState(() => _showSignup = true),
                              onOpenDailyLimit: () {
                                _selectTab(0);
                                Future.delayed(const Duration(milliseconds: 260), () {
                                  if (mounted) setState(() => _dailyLimitTrigger++);
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Subtle click-through Christmas snow particles overlay
              Positioned.fill(
                child: SnowOverlay(
                  enabled: _snowEnabled && !_showPreloader,
                  isDark: isDark,
                ),
              ),

              // Floating Bottom Pill Dock with fluid sliding active indicator
              Positioned(
                left: 16,
                right: 16,
                bottom: 14 + MediaQuery.of(context).padding.bottom,
                child: EmberResponsiveFrame(
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: p.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final pillW = constraints.maxWidth / 5.0;
                        return ValueListenableBuilder<double>(
                          valueListenable: _pageProgress,
                          builder: (_, progress, _) {
                            return SizedBox(
                              height: 44,
                              child: Stack(
                                children: [
                                  Positioned(
                                    left: progress * pillW,
                                    top: 0,
                                    bottom: 0,
                                    width: pillW,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        gradient: p.heroGradient,
                                        borderRadius: BorderRadius.circular(15),
                                        border: Border.all(color: p.heroBorder),
                                        boxShadow: [
                                          BoxShadow(
                                            color: p.heroMid.withValues(alpha: 0.35),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      _NavPill(
                                        p: p,
                                        icon: Icons.grid_view_rounded,
                                        label: 'Home',
                                        proximity: (1.0 - (progress - 0).abs()).clamp(0.0, 1.0),
                                        onTap: () => _selectTab(0),
                                      ),
                                      _NavPill(
                                        p: p,
                                        icon: Icons.timelapse_rounded,
                                        label: 'Focus',
                                        proximity: (1.0 - (progress - 1).abs()).clamp(0.0, 1.0),
                                        onTap: () => _selectTab(1),
                                      ),
                                      _NavPill(
                                        p: p,
                                        icon: Icons.schedule_rounded,
                                        label: 'Schedule',
                                        proximity: (1.0 - (progress - 2).abs()).clamp(0.0, 1.0),
                                        onTap: () => _selectTab(2),
                                      ),
                                      _NavPill(
                                        p: p,
                                        icon: Icons.auto_awesome_rounded,
                                        label: 'AI',
                                        proximity: (1.0 - (progress - 3).abs()).clamp(0.0, 1.0),
                                        onTap: () => _selectTab(3),
                                      ),
                                      _NavPill(
                                        p: p,
                                        icon: Icons.tune_rounded,
                                        label: 'Settings',
                                        proximity: (1.0 - (progress - 4).abs()).clamp(0.0, 1.0),
                                        onTap: () => _selectTab(4),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),

              if (!_showPreloader && _showOnboarding)
                Positioned.fill(
                  child: OnboardingFlashcardsScreen(
                    onFinished: () {
                      if (!mounted) return;
                      setState(() {
                        _showOnboarding = false;
                        _state['onboardingDone'] = true;
                      });
                    },
                  ),
                ),

              if (!_showPreloader && !_showOnboarding && _showSignup)
                Positioned.fill(
                  child: Builder(
                    builder: (ctx) => AtelierSignupScreen(
                      onAccountCreated: () async {
                        await _loadAll();
                        if (!mounted || !ctx.mounted) return;
                        setState(() => _showSignup = false);
                        _maybeShowStartupPermissions(ctx);
                      },
                    ),
                  ),
                ),

              if (_showPreloader)
                Builder(
                  builder: (ctx) => EmberPreloaderOverlay(
                    playSound: _preloaderSound,
                    onFinished: () {
                      if (mounted) {
                        setState(() => _showPreloader = false);
                        if (!_showOnboarding && !_showSignup) {
                          _maybeShowStartupPermissions(ctx);
                        }
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavPill extends StatelessWidget {
  final EmberPalette p;
  final IconData icon;
  final String label;
  final double proximity;
  final VoidCallback onTap;

  const _NavPill({
    required this.p,
    required this.icon,
    required this.label,
    required this.proximity,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = Color.lerp(p.muted, p.heroFg, proximity) ?? p.muted;
    final scale = 0.96 + (0.05 * proximity);
    final compact = MediaQuery.of(context).size.width < 360;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Transform.scale(
          scale: scale,
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: compact ? 15.5 : 17, color: fg),
                SizedBox(width: compact ? 3 : 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontWeight: proximity > 0.5 ? FontWeight.w700 : FontWeight.w600,
                      fontSize: compact ? 10.5 : 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
