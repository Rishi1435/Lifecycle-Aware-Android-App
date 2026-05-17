import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class StateRecoveryManager {
  static Future<Map<String, dynamic>?> restoreFromSnapshot() async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final file = File('${docsDir.path}/app_data/state_snapshot.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        final Map<String, dynamic> decoded = jsonDecode(content);
        if (decoded.containsKey('navigationStack') &&
            decoded.containsKey('formData') &&
            decoded.containsKey('scrollPositions')) {
          return decoded;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<void> saveSnapshot({
    required List<String> navigationStack,
    required Map<String, dynamic> formData,
    required Map<String, dynamic> scrollPositions,
  }) async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final appDataDir = Directory('${docsDir.path}/app_data');
      if (!await appDataDir.exists()) {
        await appDataDir.create(recursive: true);
      }
      final file = File('${appDataDir.path}/state_snapshot.json');
      final snapshot = {
        'navigationStack': navigationStack,
        'formData': formData,
        'scrollPositions': scrollPositions,
      };
      await file.writeAsString(jsonEncode(snapshot), flush: true);

      // Append state_snapshot_saved to lifecycle_events.log
      final logFile = File('${appDataDir.path}/lifecycle_events.log');
      final timestamp = '${DateTime.now().toUtc().toIso8601String().replaceAll('Z', '')}Z';
      final logLine = '[$timestamp] [state_snapshot_saved] ${jsonEncode(snapshot)}\n';
      await logFile.writeAsString(logLine, mode: FileMode.append, flush: true);
    } catch (_) {}
  }
}
