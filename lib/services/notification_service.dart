import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Системные уведомления (всплывающие) и фоновая служба «Семья на связи».
/// Работает, пока процесс приложения жив (в том числе в фоне со службой).
/// Если приложение полностью закрыто системой, уведомлений нет (нужен FCM).
class NotificationService with WidgetsBindingObserver {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool appInForeground = true;
  String lastDiag = '';

  /// Вызывается при нажатии на уведомление: payload 'chat' или 'call'.
  void Function(String payload)? onTap;
  String? launchPayload;

  static const _chatChannel = AndroidNotificationChannel(
    'mf_chat',
    'Сообщения семьи',
    description: 'Новые сообщения, SOS и звонки от близких',
    importance: Importance.high,
    playSound: true,
    enableVibration: true,
  );
  static const _serviceChannel = AndroidNotificationChannel(
    'mf_service',
    'Семья на связи',
    description: 'Постоянное уведомление, чтобы приложение работало в фоне',
    importance: Importance.low,
    playSound: false,
    enableVibration: false,
  );

  Future<void> init() async {
    if (_ready) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (r) {
          final p = r.payload ?? 'chat';
          if (onTap != null) {
            onTap!(p);
          } else {
            launchPayload = p;
          }
        },
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(_chatChannel);
      await android?.createNotificationChannel(_serviceChannel);
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        launchPayload = launch!.notificationResponse?.payload ?? 'chat';
      }
      _ready = true;
    } catch (e) {
      lastDiag = 'Уведомления: сбой инициализации: $e';
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    appInForeground = state == AppLifecycleState.resumed;
  }

  /// Запрос разрешения POST_NOTIFICATIONS (Android 13+). true, если разрешено.
  Future<bool> requestPermission() async {
    await init();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final ok = await android?.requestNotificationsPermission();
      return ok ?? true;
    } catch (e) {
      lastDiag = 'Уведомления: сбой запроса разрешения: $e';
      return false;
    }
  }

  Future<bool> areEnabled() async {
    await init();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return (await android?.areNotificationsEnabled()) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> show({
    required int id,
    required String title,
    required String body,
    String payload = 'chat',
    bool urgent = false,
  }) async {
    await init();
    if (!_ready) return;
    try {
      await _plugin.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _chatChannel.id,
            _chatChannel.name,
            channelDescription: _chatChannel.description,
            importance: urgent ? Importance.max : Importance.high,
            priority: Priority.high,
            category: urgent
                ? AndroidNotificationCategory.alarm
                : AndroidNotificationCategory.message,
            icon: '@mipmap/ic_launcher',
            styleInformation: BigTextStyleInformation(body),
            autoCancel: true,
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      lastDiag = 'Уведомления: сбой показа: $e';
    }
  }

  Future<void> cancel(int id) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id);
    } catch (_) {}
  }

  /// Фоновая служба с постоянным тихим уведомлением.
  Future<void> startKeepAlive() async {
    await init();
    if (!_ready) return;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.startForegroundService(
        1,
        'Семья на связи',
        'Моя семья проверяет новые сообщения и звонки',
        notificationDetails: AndroidNotificationDetails(
          _serviceChannel.id,
          _serviceChannel.name,
          channelDescription: _serviceChannel.description,
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          playSound: false,
          enableVibration: false,
          icon: '@mipmap/ic_launcher',
        ),
        payload: 'chat',
        startType: AndroidServiceStartType.startSticky,
        foregroundServiceTypes: {
          AndroidServiceForegroundType.foregroundServiceTypeDataSync,
        },
      );
    } catch (e) {
      lastDiag = 'Фоновая служба не запустилась: $e';
    }
  }

  Future<void> stopKeepAlive() async {
    if (!_ready) return;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.stopForegroundService();
    } catch (_) {}
  }
}
