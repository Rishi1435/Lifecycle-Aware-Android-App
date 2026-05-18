import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class ConfigurationHandler {
  static String? _lastOrientation;
  static String? _lastTheme;
  static String? _lastLocale;
  static String? _lastFontScale;

  static Future<void> handleConfigurationChange({
    required String orientation,
    required String theme,
    required String locale,
    required String fontScale,
  }) async {
    if (_lastOrientation != null && _lastOrientation != orientation) {
      await logConfigChange('orientation', _lastOrientation!, orientation);
    }
    _lastOrientation = orientation;

    if (_lastTheme != null && _lastTheme != theme) {
      await logConfigChange('theme', _lastTheme!, theme);
    }
    _lastTheme = theme;

    if (_lastLocale != null && _lastLocale != locale) {
      await logConfigChange('locale', _lastLocale!, locale);
    }
    _lastLocale = locale;

    if (_lastFontScale != null && _lastFontScale != fontScale) {
      await logConfigChange('fontScale', _lastFontScale!, fontScale);
    }
    _lastFontScale = fontScale;
  }

  static Future<void> logConfigChange(String type, String oldValue, String newValue) async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final appDataDir = Directory('${docsDir.path}/app_data');
      if (!await appDataDir.exists()) {
        await appDataDir.create(recursive: true);
      }
      final file = File('${appDataDir.path}/config_changes.json');

      List<dynamic> changes = [];
      if (await file.exists()) {
        try {
          final content = await file.readAsString();
          final parsed = jsonDecode(content);
          if (parsed is Map && parsed.containsKey('changes')) {
            changes = List.from(parsed['changes']);
          }
        } catch (_) {}
      }

      final timestamp = '${DateTime.now().toUtc().toIso8601String().replaceAll('Z', '')}Z';

      changes.add({
        'type': type,
        'oldValue': oldValue,
        'newValue': newValue,
        'timestamp': timestamp,
      });

      await file.writeAsString(jsonEncode({'changes': changes}), flush: true);

      // Append config_changed to lifecycle_events.log
      final logFile = File('${appDataDir.path}/lifecycle_events.log');
      final logLine = '[$timestamp] [config_changed] ${jsonEncode({
        'type': type,
        'newValue': newValue,
      })}\n';
      await logFile.writeAsString(logLine, mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  static Future<void> onOrientationChanged(String oldValue, String newValue) async {
    await logConfigChange('orientation', oldValue, newValue);
  }

  static Future<void> onThemeChanged(String oldValue, String newValue) async {
    await logConfigChange('theme', oldValue, newValue);
  }

  static Future<void> onLocaleChanged(String oldValue, String newValue) async {
    await logConfigChange('locale', oldValue, newValue);
  }

  static Future<void> onFontScaleChanged(String oldValue, String newValue) async {
    await logConfigChange('fontScale', oldValue, newValue);
  }
}
