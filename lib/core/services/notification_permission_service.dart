import 'package:flutter/services.dart';

class NotificationPermissionService {
  static const MethodChannel _channel = MethodChannel(
    'auto_finance/notification',
  );

  static Future<bool?> readAccess() =>
      _channel.invokeMethod<bool>('isNotificationListenerEnabled');

  static Future<bool> isEnabled() async {
    try {
      return await readAccess() ?? false;
    } catch (_) {
      return false;
    }
  }
}
