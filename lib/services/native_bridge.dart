import 'dart:convert';
import 'package:flutter/services.dart';

class StudyField {
  final String name;
  final List<String> subjects;
  const StudyField(this.name, this.subjects);
}

class NativeBridge {
  static const MethodChannel _ch = MethodChannel('com.sarthakpanda.focusguard/native');
  static const EventChannel _ev = EventChannel('com.sarthakpanda.focusguard/events');

  static Future<Map<String, int>> getAiUsage() async {
    final raw = await _ch.invokeMethod<Map>('getAiUsage');
    if (raw == null) return {'requestsToday': 0, 'requestsMonth': 0, 'tokensMonth': 0};
    return {
      'requestsToday': (raw['requestsToday'] as num?)?.toInt() ?? 0,
      'requestsMonth': (raw['requestsMonth'] as num?)?.toInt() ?? 0,
      'tokensMonth': (raw['tokensMonth'] as num?)?.toInt() ?? 0,
    };
  }

  static Future<void> recordAiUsage(int estimatedTokens) async {
    try {
      await _ch.invokeMethod('recordAiUsage', {'tokens': estimatedTokens});
    } catch (_) {}
  }

  static Future<bool> startEmergencyBreak() async {
    return (await _ch.invokeMethod<bool>('startEmergencyBreak')) ?? false;
  }

  static Future<void> resetAiUsage() async {
    try {
      await _ch.invokeMethod('resetAiUsage');
    } catch (_) {}
  }

  static const List<StudyField> studyCatalog = [
    StudyField('Computer Science & IT', [
      'Computer Networks',
      'Data Structures & Algorithms',
      'Database Management Systems',
      'Operating Systems',
      'Object Oriented Programming',
      'Software Engineering',
      'System Design',
      'Compiler Design',
      'Computer Architecture',
      'Machine Learning',
      'Artificial Intelligence',
      'Deep Learning',
      'Cybersecurity',
      'Cloud Computing',
      'Web Development',
      'Python',
      'Java',
      'C++',
      'SQL',
    ]),
    StudyField('Engineering & Core', [
      'Engineering Mathematics',
      'Digital Electronics',
      'Signal Processing',
      'Control Systems',
      'Thermodynamics',
      'Fluid Mechanics',
      'Strength of Materials',
      'Electrical Circuits',
      'VLSI Design',
      'Embedded Systems',
    ]),
    StudyField('Mathematics & Science', [
      'Mathematics',
      'Calculus',
      'Linear Algebra',
      'Probability & Statistics',
      'Discrete Mathematics',
      'Differential Equations',
      'Physics',
      'Quantum Mechanics',
      'Electromagnetism',
      'Organic Chemistry',
      'Inorganic Chemistry',
      'Physical Chemistry',
      'Biology',
      'Biotechnology',
    ]),
    StudyField('Medical & Healthcare', [
      'Human Anatomy',
      'Human Physiology',
      'Biochemistry',
      'Pathology',
      'Pharmacology',
      'Microbiology',
      'Community Medicine',
      'General Medicine',
      'Surgery',
    ]),
    StudyField('Commerce, Finance & Business', [
      'Financial Accounting',
      'Cost Accounting',
      'Microeconomics',
      'Macroeconomics',
      'Corporate Finance',
      'Investment Analysis',
      'Marketing Management',
      'Business Law',
      'Taxation',
      'Auditing',
    ]),
    StudyField('Arts, Law & Humanities', [
      'World History',
      'Modern History',
      'Political Science',
      'Constitutional Law',
      'Indian Polity',
      'Geography',
      'Sociology',
      'Psychology',
      'Philosophy',
      'English Literature',
    ]),
    StudyField('Competitive Exams', [
      'GATE',
      'UPSC',
      'JEE',
      'NEET',
      'CAT',
      'GRE',
      'GMAT',
      'IELTS',
    ]),
    StudyField('Languages & Design', [
      'Communication Skills',
      'Spanish',
      'French',
      'German',
      'Japanese',
      'UI/UX Design',
      'Figma',
      '3D Modeling',
    ]),
  ];

  static List<String> getSubjectsForFields(Iterable<String> selectedFields) {
    final seen = <String>{};
    final out = <String>[];
    final targets = selectedFields.isEmpty ? [studyCatalog.first.name] : selectedFields;
    for (final field in studyCatalog) {
      if (targets.any((t) => t.toLowerCase() == field.name.toLowerCase())) {
        for (final s in field.subjects) {
          if (seen.add(s.toLowerCase())) out.add(s);
        }
      }
    }
    if (out.isEmpty) return List<String>.from(studyCatalog.first.subjects);
    return out;
  }

  static Stream<Map<String, dynamic>> timerStream() {
    return _ev.receiveBroadcastStream().map((e) => Map<String, dynamic>.from(e as Map));
  }

  static Future<void> playPreloaderAudio() async {
    try {
      await _ch.invokeMethod('playPreloaderAudio');
    } catch (_) {}
  }

  static Future<void> stopPreloaderAudio() async {
    try {
      await _ch.invokeMethod('stopPreloaderAudio');
    } catch (_) {}
  }

  static Future<Map<String, bool>> getPermissionsStatus() async {
    final res = await _ch.invokeMethod<Map>('getPermissionsStatus');
    return (res ?? {}).map((k, v) => MapEntry(k.toString(), v == true));
  }

  static Future<void> requestPermission(String type) async {
    await _ch.invokeMethod('requestPermission', {'type': type});
  }

  static Future<Map<String, dynamic>> getState() async {
    final raw = await _ch.invokeMethod<String>('getState');
    if (raw == null || raw.isEmpty) return {};
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  static Future<void> updateSettings(Map<String, dynamic> settings) async {
    await _ch.invokeMethod('updateSettings', settings);
  }

  static Future<Map<String, dynamic>> getDashboardSummary({int dayOffset = 6, String? dateKey}) async {
    final args = <String, dynamic>{'dayOffset': dayOffset};
    if (dateKey != null && dateKey.isNotEmpty) args['dateKey'] = dateKey;
    final raw = await _ch.invokeMethod<String>('getDashboardSummary', args);
    if (raw == null || raw.isEmpty) return {};
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  static Future<List<Map<String, dynamic>>> getReminders() async {
    final raw = await _ch.invokeMethod<String>('getReminders');
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<List<Map<String, dynamic>>> addReminder({
    required String title,
    required int eventAtMs,
    int preAlertMinutes = 5,
    int repeatDaysMask = 0,
  }) async {
    final res = await _ch.invokeMethod<Map>('addReminder', {
      'title': title,
      'eventAtMs': eventAtMs,
      'preAlertMinutes': preAlertMinutes,
      'repeatDaysMask': repeatDaysMask,
    });
    final raw = res?['reminders']?.toString() ?? '[]';
    final list = jsonDecode(raw) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<List<Map<String, dynamic>>> completeReminder(int id) async {
    final raw = await _ch.invokeMethod<String>('completeReminder', {'id': id});
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<List<Map<String, dynamic>>> deleteReminder(int id) async {
    final raw = await _ch.invokeMethod<String>('deleteReminder', {'id': id});
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> checkRemindersNow() async {
    try {
      await _ch.invokeMethod('checkRemindersNow');
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> getSchedules() async {
    final raw = await _ch.invokeMethod<String>('getSchedules');
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<List<Map<String, dynamic>>> addSchedule({
    required String label,
    required int startMinutes,
    required int endMinutes,
    required int daysMask,
    required List<String> packages,
  }) async {
    final res = await _ch.invokeMethod<dynamic>('addSchedule', {
      'label': label,
      'startMinutes': startMinutes,
      'endMinutes': endMinutes,
      'daysMask': daysMask,
      'packages': packages,
    });
    String raw = '[]';
    if (res is Map) {
      raw = res['schedules']?.toString() ?? '[]';
    } else if (res is String) {
      raw = res;
    }
    if (raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<({bool ok, List<Map<String, dynamic>> schedules})> toggleSchedule(int id, bool enabled) async {
    final res = await _ch.invokeMethod<dynamic>('toggleSchedule', {
      'id': id,
      'enabled': enabled,
    });
    var ok = true;
    var raw = '[]';
    if (res is Map) {
      ok = res['ok'] != false;
      raw = res['schedules']?.toString() ?? '[]';
    } else if (res is String) {
      raw = res;
    }
    if (raw.isEmpty) return (ok: ok, schedules: <Map<String, dynamic>>[]);
    final list = jsonDecode(raw) as List;
    return (ok: ok, schedules: list.map((e) => Map<String, dynamic>.from(e as Map)).toList());
  }

  static Future<({bool ok, List<Map<String, dynamic>> schedules})> deleteSchedule(int id) async {
    final res = await _ch.invokeMethod<dynamic>('deleteSchedule', {'id': id});
    var ok = true;
    var raw = '[]';
    if (res is Map) {
      ok = res['ok'] != false;
      raw = res['schedules']?.toString() ?? '[]';
    } else if (res is String) {
      raw = res;
    }
    if (raw.isEmpty) return (ok: ok, schedules: <Map<String, dynamic>>[]);
    final list = jsonDecode(raw) as List;
    return (ok: ok, schedules: list.map((e) => Map<String, dynamic>.from(e as Map)).toList());
  }

  static Future<List<Map<String, dynamic>>> getInstalledApps() async {
    final raw = await _ch.invokeMethod<String>('getInstalledApps');
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> toggleBlockedPackage(
    String packageName,
    bool blocked, {
    bool instant = false,
    int durationMinutes = 0,
  }) async {
    await _ch.invokeMethod('toggleBlockedPackage', {
      'packageName': packageName,
      'blocked': blocked,
      'instant': instant,
      'durationMinutes': durationMinutes,
    });
  }

  static Future<bool> refreshBlocklists() async {
    return (await _ch.invokeMethod<bool>('refreshBlocklists')) ?? false;
  }

  static Future<bool> startFocus(Map<String, dynamic> config) async {
    return (await _ch.invokeMethod<bool>('startFocus', config)) ?? false;
  }

  static Future<bool> stopFocus() async {
    return (await _ch.invokeMethod<bool>('stopFocus')) ?? false;
  }

  static Future<bool> pauseFocus() async {
    return (await _ch.invokeMethod<bool>('pauseFocus')) ?? false;
  }

  static Future<bool> resumeFocus() async {
    return (await _ch.invokeMethod<bool>('resumeFocus')) ?? false;
  }

  static Future<String> exportCsv() async {
    return (await _ch.invokeMethod<String>('exportCsv')) ?? '';
  }

  static Future<void> clearHistory() async {
    await _ch.invokeMethod('clearHistory');
  }

  static Future<void> openStoreUrl(String url) async {
    await _ch.invokeMethod('openStoreUrl', {'url': url});
  }
}
