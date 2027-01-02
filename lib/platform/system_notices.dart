import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' show TZDateTime, UTC;

final systemNoticesProvider = Provider<SystemNotices>((ref) => PluginNotices());

/// A notification for the system to show. [page] opens with it.
typedef SystemNotice = ({
  int id,
  DateTime at,
  String title,
  String text,
  String page,
});

/// Notifications of the operating system.
abstract class SystemNotices {
  /// Whether the system shows scheduled notifications while the app is closed.
  /// Otherwise the app has to [show] each one when it is time.
  bool get canSchedule;

  /// Asks for permission where that is needed. False when it was refused.
  Future<bool> allow();

  /// Gets ready, and calls [onOpen] with the page of each notification that
  /// the user opens, also of the one that started the app.
  Future<void> start(void Function(String page) onOpen);

  Future<void> show(SystemNotice notice);

  /// Schedules [notices] instead of all that were scheduled before.
  Future<void> schedule(List<SystemNotice> notices);
}

class PluginNotices implements SystemNotices {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _started = false;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription: 'Reviews, events, exams, habits and the diary',
    ),
  );

  /// On Linux the system cannot, and on Windows only for installed packages.
  @override
  bool get canSchedule => switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS => true,
    _ => false,
  };

  @override
  Future<void> start(void Function(String page) onOpen) async {
    if (_started) return;
    _started = true;
    // The permission is asked for in [allow].
    const apple = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notice'),
        iOS: apple,
        macOS: apple,
        linux: LinuxInitializationSettings(defaultActionName: 'Open'),
        windows: WindowsInitializationSettings(
          appName: 'borrd',
          appUserModelId: 'io.github.danielwu05.borrd',
          // Made for borrd. It must never change.
          guid: '6f1d9f0e-3c5b-4b0e-9a57-2d1c8b7e4a90',
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload case final page?) onOpen(page);
      },
    );
    if (!canSchedule) return;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      if (launch?.notificationResponse?.payload case final page?) onOpen(page);
    }
  }

  @override
  Future<bool> allow() async {
    final allowed = switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission(),
      TargetPlatform.iOS =>
        await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, sound: true),
      TargetPlatform.macOS =>
        await _plugin
            .resolvePlatformSpecificImplementation<
              MacOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, sound: true),
      _ => true,
    };
    return allowed ?? true;
  }

  @override
  Future<void> show(SystemNotice notice) => _plugin.show(
    id: notice.id,
    title: notice.title,
    body: notice.text,
    notificationDetails: _details,
    payload: notice.page,
  );

  @override
  Future<void> schedule(List<SystemNotice> notices) async {
    await _plugin.cancelAllPendingNotifications();
    for (final notice in notices) {
      await _plugin.zonedSchedule(
        id: notice.id,
        title: notice.title,
        body: notice.text,
        // A moment, whatever the time zone is called.
        scheduledDate: TZDateTime.from(notice.at, UTC),
        notificationDetails: _details,
        // Some minutes late at most, and needs no permission for alarms.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: notice.page,
      );
    }
  }
}

class FakeNotices implements SystemNotices {
  @override
  bool canSchedule = true;
  bool allows = true;
  final shown = <SystemNotice>[];
  List<SystemNotice> scheduled = const [];
  void Function(String page)? open;

  @override
  Future<bool> allow() async => allows;

  @override
  Future<void> start(void Function(String page) onOpen) async => open = onOpen;

  @override
  Future<void> show(SystemNotice notice) async => shown.add(notice);

  @override
  Future<void> schedule(List<SystemNotice> notices) async =>
      scheduled = notices;
}
