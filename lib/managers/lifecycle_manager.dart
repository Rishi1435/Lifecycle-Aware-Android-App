import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class LifecycleManager extends ChangeNotifier {
  String lifecycleState = 'detached';
  int? lastPauseTimestamp;
  int configurationChangeCount = 0;

  Future<void> onAppResumed() async {
    lifecycleState = 'resumed';
    notifyListeners();
    await logLifecycleEvent('app_resumed', {});
  }

  Future<void> onAppPaused() async {
    lifecycleState = 'paused';
    lastPauseTimestamp = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
    await logLifecycleEvent('app_paused', {});
  }

  Future<void> onAppInactive() async {
    lifecycleState = 'inactive';
    notifyListeners();
    await logLifecycleEvent('app_inactive', {});
  }

  Future<void> onAppDetached() async {
    lifecycleState = 'detached';
    notifyListeners();
    await logLifecycleEvent('app_detached', {});
  }

  Future<void> incrementConfigChangeCount() async {
    configurationChangeCount++;
    notifyListeners();
  }

  Future<void> logLifecycleEvent(String eventType, Map<String, dynamic> metadata) async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final appDataDir = Directory('${docsDir.path}/app_data');
      if (!await appDataDir.exists()) {
        await appDataDir.create(recursive: true);
      }
      final file = File('${appDataDir.path}/lifecycle_events.log');
      final timestamp = '${DateTime.now().toUtc().toIso8601String().replaceAll('Z', '')}Z';
      final logLine = '[$timestamp] [$eventType] ${jsonEncode(metadata)}\n';
      await file.writeAsString(logLine, mode: FileMode.append, flush: true);
    } catch (_) {}
  }
}
