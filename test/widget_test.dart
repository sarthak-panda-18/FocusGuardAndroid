import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:focusguard/main.dart';
import 'package:focusguard/screens/atelier_signup_screen.dart';
import 'package:focusguard/screens/focus_screen.dart';
import 'package:focusguard/screens/onboarding_flashcards_screen.dart';
import 'package:focusguard/screens/settings_screen.dart';
import 'package:focusguard/services/native_bridge.dart';
import 'package:focusguard/theme/ember_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.sarthakpanda.focusguard/native');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        switch (call.method) {
          case 'getPermissionsStatus':
            return {
              'usageStats': true,
              'accessibility': true,
              'vpn': true,
              'overlay': true,
              'notifications': true,
              'battery': true,
            };
          case 'getState':
            return '{"isActive":false,"isPaused":false,"selectedMinutes":45,"darkTheme":false,"onboardingDone":true,"accountCreated":true,"accountEmail":"panda@studio.com","hasActiveSchedule":false,"schedules":[],"preloaderSound":false,"userName":"Panda","studyFields":"Computer Science & IT|Competitive Exams","streakDays":2,"bestStreak":5,"completedCount":4}';
          case 'getDashboardSummary':
            return '{"hasUsagePermission":true,"selectedDayOffset":6,"selectedDateKey":"2026-12-22","todayDateKey":"2026-12-22","isToday":true,"isCustomPastDate":false,"todayTotalSeconds":5160,"selectedTotalSeconds":5160,"workDevPercent":65,"unlockCount":37,"dailyLabels":["Mon","Tue","Wed","Thu","Fri","Sat","Sun"],"dailySeconds":[1200,1500,1800,2400,2100,1900,5160],"hourlySeconds":[0,0,0,0,0,0,0,0,600,900,800,700,600,0,0,0,0,0,0,0,0,0,0,0],"topApps":[]}';
          case 'getReminders':
            return '[]';
          case 'getSchedules':
            return '[]';
          case 'getInstalledApps':
            return '[]';
          default:
            return true;
        }
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('Duration and clock formatters work cleanly', () {
    expect(formatDuration(0), '0s');
    expect(formatDuration(45), '45s');
    expect(formatDuration(125), '2m 5s');
    expect(formatDuration(3665), '1h 1m 5s');
    expect(formatClock(45 * 60), '45:00');
    expect(formatClock(3661), '01:01:01');
  });

  test('Study catalog includes all 8 fields and multi-field merging works', () {
    expect(NativeBridge.studyCatalog.length, 8);
    expect(NativeBridge.studyCatalog.first.name, 'Computer Science & IT');
    final merged = NativeBridge.getSubjectsForFields(['Computer Science & IT', 'Competitive Exams']);
    expect(merged, contains('Python'));
    expect(merged, contains('GATE'));
    expect(merged.length, 27);
  });

  testWidgets('FocusGuardApp renders v1.1.1.0 Dashboard, Focus, Schedules & Settings', (WidgetTester tester) async {
    await tester.pumpWidget(const FocusGuardApp());
    await tester.pump();
    expect(find.text('FocusGuard'), findsOneWidget);
    expect(find.text('Tap to skip'), findsOneWidget);

    await tester.tap(find.text('Tap to skip'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Dashboard'), findsWidgets);
    expect(find.textContaining('Panda'), findsOneWidget);
    expect(find.text('Stay locked in'), findsOneWidget);
    expect(find.text('of 6h daily limit'), findsOneWidget);
    expect(find.textContaining('left today'), findsOneWidget);
    expect(find.text('Top Websites'), findsNothing);
    expect(find.text('Eye wellness'), findsNothing);

    // Switch to Focus tab and verify Shield Permissions moved out
    await tester.tap(find.text('Focus'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Start focus'), findsOneWidget);
    expect(find.text('Android Shield Permissions'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Fields of study (choose multiple)'),
      300,
      scrollable: find.descendant(of: find.byType(FocusScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('Fields of study (choose multiple)'), findsOneWidget);

    // Switch to Schedules tab and verify 8:30 AM – 5:00 PM builder
    await tester.tap(find.text('Schedules'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('New schedule'), findsOneWidget);
    expect(find.text('8:30 AM'), findsOneWidget);
    expect(find.text('5:00 PM'), findsOneWidget);

    // Switch to Settings tab and verify Android Shield Permissions + v1.1.1.0 changelog
    await tester.tap(find.text('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('20-20-20 Eye Break Reminders'), findsNothing);
    expect(find.text('Account page'), findsNothing);
    expect(find.text('Espresso Dark Theme'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Android Shield Permissions'),
      300,
      scrollable: find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('Android Shield Permissions'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('v1.1.1.0'),
      300,
      scrollable: find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('v1.1.1.0'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('AtelierSignupScreen renders pendant lamp signup form cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AtelierSignupScreen(onAccountCreated: () {}),
      ),
    );
    await tester.pump();
    expect(find.text('Create account'), findsWidgets);
    expect(find.text('FULL NAME'), findsOneWidget);
    expect(find.text('EMAIL'), findsOneWidget);
    expect(find.text('PASSWORD'), findsOneWidget);
    expect(find.text('CONFIRM PASSWORD'), findsOneWidget);
  });

  testWidgets('OnboardingFlashcardsScreen renders FocusGuard cards cleanly', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingFlashcardsScreen(onFinished: () {}),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.text('Welcome to FocusGuard'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
  });
}
