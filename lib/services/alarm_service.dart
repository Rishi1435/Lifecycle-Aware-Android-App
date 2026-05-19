import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class AlarmService {
  static const MethodChannel _channel = MethodChannel('com.example.lifecycle/foreground_service');

  static Future<void> scheduleExactAlarm(DateTime alarmTime, String alarmId) async {
    // 1. Invoke native method channel
    await _channel.invokeMethod('scheduleExactAlarm', {
      'alarmId': alarmId,
      'alarmTimeMs': alarmTime.millisecondsSinceEpoch,
    });

    // 2. Write to scheduled_alarms.json
    final docsDir = await getApplicationDocumentsDirectory();
    final appDataDir = Directory('${docsDir.path}/app_data');
    if (!await appDataDir.exists()) {
      await appDataDir.create(recursive: true);
    }
    final file = File('${appDataDir.path}/scheduled_alarms.json');

    List<dynamic> alarmsList = [];
    if (await file.exists()) {
      try {
        final content = await file.readAsString();
        final data = jsonDecode(content);
        if (data is Map && data.containsKey('alarms')) {
          alarmsList = List.from(data['alarms']);
        }
      } catch (_) {}
    }

    // Remove if already exists with same ID
    alarmsList.removeWhere((item) => item['id'] == alarmId);

    final isoScheduled = '${alarmTime.toUtc().toIso8601String().replaceAll('Z', '')}Z';
    final isoCreated = '${DateTime.now().toUtc().toIso8601String().replaceAll('Z', '')}Z';

    alarmsList.add({
      'id': alarmId,
      'scheduledTime': isoScheduled,
      'triggered': false,
      'createdAt': isoCreated,
    });

    final newContent = jsonEncode({'alarms': alarmsList});
    await file.writeAsString(newContent, flush: true);

    // 3. Log event to lifecycle_events.log
    final logFile = File('${appDataDir.path}/lifecycle_events.log');
    final logLine = '[$isoCreated] [alarm_scheduled] ${jsonEncode({
      'id': alarmId,
      'scheduledTime': isoScheduled,
    })}\n';
    await logFile.writeAsString(logLine, mode: FileMode.append, flush: true);
  }
}
