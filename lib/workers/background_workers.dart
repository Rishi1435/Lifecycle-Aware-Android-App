import 'dart:convert';
import 'dart:io';
import 'package:workmanager/workmanager.dart';
import 'package:path_provider/path_provider.dart';

const syncDataTask = "syncDataTask";
const cleanupTask = "cleanupTask";
const healthCheckTask = "healthCheckTask";

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    final startTime = DateTime.now();
    bool success = false;
    try {
      if (task == syncDataTask) {
        // Simulate sync workload
        await Future.delayed(const Duration(seconds: 1));
        success = true;
      } else if (task == cleanupTask) {
        // Simulate cleanup workload
        await Future.delayed(const Duration(seconds: 1));
        success = true;
      } else if (task == healthCheckTask) {
        // Simulate health check workload
        await Future.delayed(const Duration(seconds: 1));
        success = true;
      }
    } catch (_) {
      success = false;
    }

    final duration = DateTime.now().difference(startTime).inMilliseconds;

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final appDataDir = Directory('${docsDir.path}/app_data');
      if (!await appDataDir.exists()) {
        await appDataDir.create(recursive: true);
      }
      final file = File('${appDataDir.path}/worker_executions.json');

      List<dynamic> executions = [];
      if (await file.exists()) {
        try {
          final content = await file.readAsString();
          final parsed = jsonDecode(content);
          if (parsed is Map && parsed.containsKey('executions')) {
            executions = List.from(parsed['executions']);
          }
        } catch (_) {}
      }

      final isoTimestamp = '${startTime.toUtc().toIso8601String().replaceAll('Z', '')}Z';

      executions.add({
        'taskName': task,
        'timestamp': isoTimestamp,
        'success': success,
        'duration_ms': duration,
      });

      await file.writeAsString(jsonEncode({'executions': executions}), flush: true);

      // Append to lifecycle_events.log as well
      final logFile = File('${appDataDir.path}/lifecycle_events.log');
      final logLine = '[$isoTimestamp] [background_task_executed] ${jsonEncode({
        'taskName': task,
        'success': success,
        'duration_ms': duration,
      })}\n';
      await logFile.writeAsString(logLine, mode: FileMode.append, flush: true);
    } catch (_) {}

    return Future.value(success);
  });
}

class BackgroundWorkersManager {
  static Future<void> initialize() async {
    await Workmanager().initialize(
      callbackDispatcher,
    );
  }

  static Future<void> scheduleTasks() async {
    // syncDataTask: frequency 15 min
    await Workmanager().registerPeriodicTask(
      "sync_data_unique_id",
      syncDataTask,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );

    // cleanupTask: frequency daily
    await Workmanager().registerPeriodicTask(
      "cleanup_unique_id",
      cleanupTask,
      frequency: const Duration(hours: 24),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );

    // healthCheckTask: frequency 30 min
    await Workmanager().registerPeriodicTask(
      "health_check_unique_id",
      healthCheckTask,
      frequency: const Duration(minutes: 30),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }
}
