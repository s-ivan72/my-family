import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_family/main.dart';
import 'package:my_family/screens/call_screen.dart';
import 'package:my_family/services/call_alert_service.dart';
import 'package:my_family/services/call_service.dart';
import 'package:my_family/services/cloud_service.dart';
import 'package:my_family/state/family_controller.dart';

class _FakeCloud implements CloudService {
  final sent = <String>[];

  @override
  Future<void> sendSignal({
    required String familyId,
    required String callId,
    required String toUser,
    required String type,
    String payload = '',
  }) async {
    sent.add(type);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _channelName = 'ru.myfamily.app/call_alert';

/// Подменяет нативный канал и записывает вызовы.
List<MethodCall> _mockNative({Map<String, Object?> replies = const {}}) {
  final log = <MethodCall>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel(_channelName), (c) async {
        log.add(c);
        return replies[c.method];
      });
  return log;
}

CallSignal _offer({String callId = 'c1', String from = 'u2'}) => CallSignal(
  id: 's1',
  familyId: 'f1',
  callId: callId,
  fromUser: from,
  toUser: 'u1',
  type: 'offer',
  payload: '{"sdp":"x","type":"offer"}',
  createdAt: DateTime.now().toUtc(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          null,
        );
  });

  CallService makeService(CallAlertService alerts, _FakeCloud cloud) =>
      CallService(
        cloud: cloud,
        familyId: () => 'f1',
        nameOf: (id) => 'Мама',
        alerts: alerts,
      );

  test('входящий звонок -> startIncomingRing, сброс -> stopAll', () async {
    final log = _mockNative();
    final alerts = CallAlertService();
    final cloud = _FakeCloud();
    final calls = makeService(alerts, cloud);

    await calls.debugHandleSignal(_offer());
    expect(calls.phase, CallPhase.incoming);
    expect(log.map((c) => c.method), ['startIncomingRing']);
    expect((log.first.arguments as Map)['callerName'], 'Мама');
    expect((log.first.arguments as Map)['ringtoneUri'], isNull);

    await calls.decline();
    expect(log.map((c) => c.method).last, 'stopAll');
    expect(calls.phase, CallPhase.ended);
    expect(cloud.sent, contains('decline'));
    calls.dispose();
  });

  test('«Принять» из уведомления: stopAll до установки соединения', () async {
    final log = _mockNative();
    final alerts = CallAlertService();
    final calls = makeService(alerts, _FakeCloud());
    // Разрешение на микрофон: подменяем канал permission_handler (выдано).
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          (c) async => c.method == 'checkPermissionStatus' ? 1 : null,
        );

    await calls.debugHandleSignal(_offer());
    log.clear();
    calls.handleExternalAction('accept');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(log.map((c) => c.method).first, 'stopAll');
    expect(calls.phase, isNot(CallPhase.incoming));
    calls.dispose();
  });

  test('«Сбросить» из уведомления сбрасывает звонок', () async {
    final log = _mockNative();
    final alerts = CallAlertService();
    final cloud = _FakeCloud();
    final calls = makeService(alerts, cloud);
    await calls.debugHandleSignal(_offer());
    calls.handleExternalAction('decline');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cloud.sent, contains('decline'));
    expect(log.map((c) => c.method), contains('stopAll'));
    calls.dispose();
  });

  test('исходящий звонок -> startOutgoingTone, ошибка -> stopAll', () async {
    final log = _mockNative();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/permissions/methods'),
          (c) async => c.method == 'checkPermissionStatus' ? 1 : null,
        );
    final alerts = CallAlertService();
    final calls = makeService(alerts, _FakeCloud());
    // В тесте нет WebRTC: создание соединения падает, звонок завершается ошибкой.
    await calls.startCall('u2', 'Папа');
    final methods = log.map((c) => c.method).toList();
    expect(methods.first, 'startOutgoingTone');
    expect(methods, contains('stopAll'));
    expect(methods.indexOf('stopAll'), greaterThan(0));
    calls.dispose();
  });

  test('своя мелодия сохраняется и передаётся в startIncomingRing', () async {
    final log = _mockNative(
      replies: {
        'pickAudioFile': {
          'uri': '/data/files/custom_ringtone',
          'title': 'song.mp3',
        },
        'pickSystemRingtone': {
          'uri': 'content://media/internal/audio/media/7',
          'title': 'Oxygen',
        },
      },
    );
    final alerts = CallAlertService();
    await alerts.load();
    expect(alerts.ringtoneTitle, CallAlertService.defaultRingtoneTitle);
    expect(alerts.hasCustomRingtone, isFalse);

    expect(await alerts.pickAudioFile(), isTrue);
    expect(alerts.ringtoneTitle, 'song.mp3');

    // Новый экземпляр читает сохранённое.
    final reloaded = CallAlertService();
    await reloaded.load();
    expect(reloaded.ringtoneUri, '/data/files/custom_ringtone');
    expect(reloaded.ringtoneTitle, 'song.mp3');

    log.clear();
    await reloaded.startIncomingRing('Мама');
    expect(
      (log.single.arguments as Map)['ringtoneUri'],
      '/data/files/custom_ringtone',
    );

    expect(await alerts.pickSystemRingtone(), isTrue);
    expect(alerts.ringtoneUri, 'content://media/internal/audio/media/7');

    await alerts.resetRingtone();
    expect(alerts.ringtoneUri, isNull);
    final again = CallAlertService();
    await again.load();
    expect(again.ringtoneTitle, CallAlertService.defaultRingtoneTitle);
  });

  test(
    'отмена выбора мелодии ничего не меняет, превью включается и стоп',
    () async {
      final log = _mockNative();
      final alerts = CallAlertService();
      await alerts.load();
      expect(await alerts.pickSystemRingtone(), isFalse);
      expect(alerts.hasCustomRingtone, isFalse);
      await alerts.previewRingtone();
      expect(alerts.previewing, isTrue);
      await alerts.stopPreview();
      expect(alerts.previewing, isFalse);
      expect(log.map((c) => c.method), [
        'pickSystemRingtone',
        'previewRingtone',
        'stopPreview',
      ]);
    },
  );

  test(
    'действие из уведомления, пришедшее при запуске, доходит до слушателя',
    () async {
      _mockNative(replies: {'getPendingCallAction': 'accept'});
      final alerts = CallAlertService();
      String? got;
      alerts.onCallAction = (a) => got = a;
      await alerts.init();
      expect(got, 'accept');
    },
  );

  testWidgets('Настройки: блок «Мелодия звонка» и «Настройки батареи»', (
    tester,
  ) async {
    final log = _mockNative(
      replies: {
        'pickSystemRingtone': {
          'uri': 'content://media/internal/audio/media/9',
          'title': 'Hello',
        },
        'pickAudioFile': {'uri': '/f/custom_ringtone', 'title': 'my.mp3'},
      },
    );
    final alerts = CallAlertService();
    final controller = FamilyController(
      enableDeviceSensors: false,
      alerts: alerts,
    );
    await controller.load();
    await controller.enterDemoFamily();
    await tester.pumpWidget(MyFamilyApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drawer_settings')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('ringtone_title')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Мелодия звонка'), findsOneWidget);
    expect(find.text('Системная мелодия телефона'), findsOneWidget);
    expect(find.text('Из мелодий'), findsOneWidget);
    expect(find.text('Свой файл (MP3)'), findsOneWidget);
    expect(find.text('Прослушать'), findsOneWidget);
    expect(find.text('По умолчанию'), findsNothing);

    await tester.tap(find.byKey(const Key('ringtone_pick_system')));
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('По умолчанию'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ringtone_pick_file')));
    await tester.pumpAndSettle();
    expect(find.text('my.mp3'), findsOneWidget);
    expect(alerts.ringtoneUri, '/f/custom_ringtone');

    await tester.tap(find.byKey(const Key('ringtone_preview')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Стоп'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ringtone_preview')));
    await tester.pump();
    expect(find.text('Прослушать'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ringtone_reset')));
    await tester.pumpAndSettle();
    expect(find.text('Системная мелодия телефона'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('battery_settings_button')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Звонки на заблокированном экране'), findsOneWidget);
    await tester.tap(find.byKey(const Key('battery_settings_button')));
    await tester.pump();
    expect(log.map((c) => c.method), contains('openBatterySettings'));
    // Превью использует таймер 8 с: закрываем его.
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('Экран звонка: подпись «Входящий звонок • Моя семья»', (
    tester,
  ) async {
    _mockNative();
    final calls = CallService(
      cloud: _FakeCloud(),
      familyId: () => 'f1',
      nameOf: (id) => 'Мама',
      alerts: CallAlertService(),
    );
    await calls.debugHandleSignal(_offer());
    await tester.pumpWidget(MaterialApp(home: CallScreen(calls: calls)));
    expect(find.text('Входящий звонок • Моя семья'), findsOneWidget);
    expect(find.text('Мама'), findsOneWidget);
    expect(find.byKey(const Key('call_accept')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    calls.dispose();
  });
}
