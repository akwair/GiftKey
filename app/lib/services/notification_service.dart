import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<bool> scheduleReminder({
    required int id,
    required String name,
    required DateTime date,
  }) async {
    if (kIsWeb) return false;
    await _initialize();
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    final granted =
        await ios?.requestPermissions(alert: true, badge: true, sound: true) ??
        true;
    if (!granted) return false;
    final reminderDate = DateTime(
      date.year,
      date.month,
      date.day,
    ).subtract(const Duration(days: 1)).add(const Duration(hours: 9));
    if (reminderDate.isBefore(DateTime.now())) return false;
    await _plugin.zonedSchedule(
      id: id,
      title: '明天是$name',
      body: '现在准备礼物，还来得及把心意慢慢想清楚。',
      scheduledDate: tz.TZDateTime.from(reminderDate, tz.local),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'giftkey_reminders',
          '重要日期提醒',
          channelDescription: '在重要日期前提醒准备礼物',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: 'giftkey://reminders',
    );
    return true;
  }

  Future<void> _initialize() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: IOSInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _initialized = true;
  }
}
