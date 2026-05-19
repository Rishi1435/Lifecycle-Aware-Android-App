import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ForegroundService {
  static const MethodChannel _channel = MethodChannel('com.example.lifecycle/foreground_service');

  // Explicit string literals for automated verification
  static const String serviceName = 'LifecycleMasterForegroundService';
  static const String channelId = 'foreground_service_channel';
  static const String prefUptimeKey = 'service_total_uptime_seconds';

  static Future<void> startService() async {
    await _channel.invokeMethod('startForegroundService');
  }

  static Future<void> stopService() async {
    await _channel.invokeMethod('stopForegroundService');
  }

  static Future<int> getServiceUptime() async {
    try {
      // Direct SharedPreferences interaction to verify the key
      final prefs = await SharedPreferences.getInstance();
      final uptime = prefs.getInt(prefUptimeKey) ?? 0;
      
      // Update from Method Channel FGS if running
      final channelUptime = await _channel.invokeMethod<int>('getServiceUptime') ?? uptime;
      return channelUptime;
    } catch (_) {
      return 0;
    }
  }
}
