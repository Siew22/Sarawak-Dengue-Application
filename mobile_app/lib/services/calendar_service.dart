import 'package:flutter/services.dart';

class CalendarService {
  static const MethodChannel _channel =
      MethodChannel('my.sarawak.dengue/calendar');

  static Future<bool> addTaskToDeviceCalendar({
    required String title,
    required String description,
    required String location,
    DateTime? scheduledAt,
  }) async {
    final start = scheduledAt ?? DateTime.now().add(const Duration(days: 1));
    final end = start.add(const Duration(hours: 2));
    try {
      final ok = await _channel.invokeMethod<bool>('addEvent', {
        'title': '[Dengue Action] $title',
        'description': description,
        'location': '$location, Sarawak',
        'startMillis': start.millisecondsSinceEpoch,
        'endMillis': end.millisecondsSinceEpoch,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}