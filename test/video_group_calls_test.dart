import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_family/models/call_log.dart';
import 'package:my_family/models/family_models.dart';
import 'package:my_family/screens/call_screen.dart';
import 'package:my_family/screens/calls_tab.dart';
import 'package:my_family/screens/map_tab.dart';
import 'package:my_family/services/call_alert_service.dart';
import 'package:my_family/services/call_service.dart';
import 'package:my_family/services/cloud_service.dart';
import 'package:my_family/state/family_controller.dart';

class _FakeCloud implements CloudService {
  _FakeCloud({this.uid = 'me-1', this.members = const []});

  final String uid;
  final List<CloudMember> members;
  final sent = <Map<String, String>>[];

  @override
  String? get userId => uid;

  @override
  Future<void> sendSignal({
    required String familyId,
    required String callId,
    required String toUser,
    required String type,
    String payload = '',
  }) async {
    sent.add({
      'familyId': familyId,
      'callId': callId,
      'toUser': toUser,
      'type': type,
      'payload': payload,
    });
  }

  @override
  Future<List<CloudMember>> fetchMembers(String familyId) async => members;

  @override
  Future<List<CloudMessage>> fetchMessages(String familyId) async => const [];

  @override
  Future<void> ensureSignedIn() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _channelName = 'ru.myfamily.app/call_alert';

List<MethodCall> _mockNativeAlerts() {
  final log = <MethodCall>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel(_channelName), (c) async {
        log.add(c);
        return null;
      });
  return log;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(_channelName), null);
  });

  test('CallLogEntry isVideo round-trip and legacy JSON fallback', () {
    final videoEntry = CallLogEntry(
      id: 'v1',
      peerId: 'u2',
      peerName: 'Елена',
      incoming: false,
      outcome: CallOutcome.answered,
      at: DateTime(2026, 12, 21, 18, 30),
      durationSec: 95,
      isVideo: true,
    );
    expect(videoEntry.typeLabel, 'Видеозвонок');
    final decoded = CallLogEntry.decodeList(
      CallLogEntry.encodeList([videoEntry]),
    );
    expect(decoded.single.isVideo, isTrue);
    expect(decoded.single.typeLabel, 'Видеозвонок');

    // Старый формат JSON из v0.3.6 без поля isVideo
    final legacyRaw = jsonEncode([
      {
        'id': 'old1',
        'peerId': 'u2',
        'peerName': 'Анна',
        'incoming': true,
        'outcome': 'missed',
        'at': DateTime(2026, 12, 20, 10, 0).toIso8601String(),
        'durationSec': 0,
      },
    ]);
    final legacy = CallLogEntry.decodeList(legacyRaw);
    expect(legacy.single.isVideo, isFalse);
    expect(legacy.single.typeLabel, 'Голосовой звонок');
  });

  test('CallAlertService.startIncomingRing forwards isVideo flag', () async {
    final log = _mockNativeAlerts();
    final alerts = CallAlertService();
    await alerts.startIncomingRing('Ольга', isVideo: true);
    await alerts.startIncomingRing('Иван');

    expect(log.length, 2);
    expect(log[0].method, 'startIncomingRing');
    expect((log[0].arguments as Map)['isVideo'], isTrue);
    expect((log[0].arguments as Map)['callerName'], 'Ольга');
    expect((log[1].arguments as Map)['isVideo'], isFalse);
    alerts.dispose();
  });

  test(
    'Incoming video offer triggers video ring & CallScreen video badge',
    () async {
      final log = _mockNativeAlerts();
      final cloud = _FakeCloud();
      final alerts = CallAlertService();
      final calls = CallService(
        cloud: cloud,
        familyId: () => 'fam-1',
        nameOf: (_) => 'Мария',
        alerts: alerts,
      );

      await calls.debugHandleSignal(
        CallSignal(
          id: 'sig-1',
          familyId: 'fam-1',
          callId: 'call-vid-1',
          fromUser: 'u-maria',
          toUser: 'me-1',
          type: 'offer',
          payload: jsonEncode({
            'sdp': 'v=0',
            'type': 'offer',
            'video': true,
            'caller_name': 'Мария',
            'peers': [],
          }),
          createdAt: DateTime.now().toUtc(),
        ),
      );

      expect(calls.phase, CallPhase.incoming);
      expect(calls.isVideo, isTrue);
      expect(
        log.any(
          (m) =>
              m.method == 'startIncomingRing' &&
              (m.arguments as Map)['isVideo'] == true,
        ),
        isTrue,
      );

      await calls.decline();
      calls.dispose();
      alerts.dispose();
    },
  );

  test(
    'Group call: one peer hangup keeps call active until last leaves',
    () async {
      _mockNativeAlerts();
      final cloud = _FakeCloud();
      final alerts = CallAlertService();
      final calls = CallService(
        cloud: cloud,
        familyId: () => 'fam-1',
        nameOf: (id) => id,
        alerts: alerts,
      );

      calls.debugSetActiveCall(
        callId: 'grp-1',
        isVideo: true,
        participants: const [
          CallParticipant(
            id: 'u2',
            name: 'Елена',
            status: PeerStatus.connected,
          ),
          CallParticipant(
            id: 'u3',
            name: 'Сергей',
            status: PeerStatus.connected,
          ),
        ],
      );

      expect(calls.participants.length, 2);
      expect(
        await calls.addParticipant('u2', 'Елена'),
        'Этот участник уже в звонке.',
      );

      // Первый участник выходит -> звонок продолжается с оставшимся
      await calls.debugHandleSignal(
        CallSignal(
          id: 'h1',
          familyId: 'fam-1',
          callId: 'grp-1',
          fromUser: 'u2',
          toUser: 'me-1',
          type: 'hangup',
          payload: '',
          createdAt: DateTime.now().toUtc(),
        ),
      );
      expect(calls.phase, CallPhase.active);
      expect(calls.participants.length, 1);
      expect(calls.participants.single.id, 'u3');

      // Последний участник выходит -> звонок завершается
      await calls.debugHandleSignal(
        CallSignal(
          id: 'h2',
          familyId: 'fam-1',
          callId: 'grp-1',
          fromUser: 'u3',
          toUser: 'me-1',
          type: 'hangup',
          payload: '',
          createdAt: DateTime.now().toUtc(),
        ),
      );
      expect(calls.phase, CallPhase.ended);
      calls.dispose();
      alerts.dispose();
    },
  );

  testWidgets('FamilyCallTile & MapTab show audio and video call buttons', (
    tester,
  ) async {
    _mockNativeAlerts();
    final cloud = _FakeCloud(
      uid: 'me-1',
      members: [
        CloudMember(
          userId: 'me-1',
          name: 'Иван',
          lat: 56.01,
          lng: 92.89,
          battery: 90,
          updatedAt: DateTime.now(),
        ),
        CloudMember(
          userId: 'u2',
          name: 'Елена',
          lat: 56.02,
          lng: 92.90,
          battery: 80,
          updatedAt: DateTime.now(),
        ),
      ],
    );
    SharedPreferences.setMockInitialValues({
      'mf_profile_v1': jsonEncode(
        const FamilyProfile(
          userName: 'Иван',
          familyName: 'Семья',
          inviteCode: 'AB12CD',
          familyId: 'fam-1',
        ).toJson(),
      ),
      'mf_call_log_v1': CallLogEntry.encodeList([
        CallLogEntry(
          id: 'log-v1',
          peerId: 'u2',
          peerName: 'Елена',
          incoming: false,
          outcome: CallOutcome.answered,
          at: DateTime(2026, 12, 21, 19, 0),
          durationSec: 45,
          isVideo: true,
        ),
      ]),
    });

    final controller = FamilyController(
      cloud: cloud,
      enableDeviceSensors: false,
    );
    await controller.load();
    await controller.syncNow();

    // 1. CallsTab (содержит FamilyCallTile и историю с видеозвонком)
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CallsTab(controller: controller, onOpenInvite: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('family_call_u2')), findsOneWidget);
    expect(find.byKey(const Key('family_video_call_u2')), findsOneWidget);
    expect(find.textContaining('Видеозвонок'), findsOneWidget);
    expect(find.byKey(const Key('call_redial_log-v1')), findsOneWidget);

    // 2. MapTab показывает обе кнопки рядом с реальным участником
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MapTab(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('call_u2')), findsOneWidget);
    expect(find.byKey(const Key('video_call_u2')), findsOneWidget);
    controller.dispose();
  });

  testWidgets(
    'CallScreen video UI, incoming video badge, and add participant sheet',
    (tester) async {
      _mockNativeAlerts();
      final cloud = _FakeCloud(
        uid: 'me-1',
        members: [
          CloudMember(
            userId: 'me-1',
            name: 'Иван',
            lat: 56.01,
            lng: 92.89,
            battery: 90,
            updatedAt: DateTime.now(),
          ),
          CloudMember(
            userId: 'u2',
            name: 'Елена',
            lat: 56.02,
            lng: 92.90,
            battery: 80,
            updatedAt: DateTime.now(),
          ),
          CloudMember(
            userId: 'u3',
            name: 'Сергей',
            lat: 56.03,
            lng: 92.91,
            battery: 70,
            updatedAt: DateTime.now(),
          ),
        ],
      );
      SharedPreferences.setMockInitialValues({
        'mf_profile_v1': jsonEncode(
          const FamilyProfile(
            userName: 'Иван',
            familyName: 'Семья',
            inviteCode: 'AB12CD',
            familyId: 'fam-1',
          ).toJson(),
        ),
      });

      final controller = FamilyController(
        cloud: cloud,
        enableDeviceSensors: false,
      );
      await controller.load();
      await controller.syncNow();
      final calls = controller.calls!;

      // Входящий видеозвонок
      await calls.debugHandleSignal(
        CallSignal(
          id: 's-in-v',
          familyId: 'fam-1',
          callId: 'c-in-v',
          fromUser: 'u2',
          toUser: 'me-1',
          type: 'offer',
          payload: jsonEncode({
            'sdp': 'v=0',
            'type': 'offer',
            'video': true,
            'caller_name': 'Елена',
          }),
          createdAt: DateTime.now().toUtc(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CallScreen(calls: calls, controller: controller),
        ),
      );
      await tester.pump();
      expect(find.text('Входящий видеозвонок • Моя семья'), findsOneWidget);
      expect(find.byKey(const Key('call_accept')), findsOneWidget);

      // Активный видеозвонок с Еленой + шторка добавления Сергея
      calls.debugSetActiveCall(
        callId: 'c-act-v',
        isVideo: true,
        participants: const [
          CallParticipant(
            id: 'u2',
            name: 'Елена',
            status: PeerStatus.connected,
          ),
        ],
      );
      await tester.pump();

      expect(find.byKey(const Key('local_video_pip')), findsOneWidget);
      expect(find.byKey(const Key('call_toggle_video')), findsOneWidget);
      expect(find.byKey(const Key('call_switch_camera')), findsOneWidget);
      expect(find.byKey(const Key('call_add_participant')), findsOneWidget);

      await tester.tap(find.byKey(const Key('call_add_participant')));
      await tester.pumpAndSettle();

      expect(find.text('Добавить участника в звонок'), findsOneWidget);
      // Елена уже в звонке — её нет в списке; Сергей доступен!
      expect(find.byKey(const Key('add_participant_u2')), findsNothing);
      expect(find.byKey(const Key('add_participant_u3')), findsOneWidget);
      expect(find.text('Сергей'), findsOneWidget);

      controller.dispose();
    },
  );

  testWidgets(
    'Кнопки звонка и видеозвонка: чисто белые иконки на изумрудном и терракотовом',
    (tester) async {
      _mockNativeAlerts();
      final cloud = _FakeCloud(
        uid: 'me-1',
        members: [
          CloudMember(
            userId: 'me-1',
            name: 'Иван',
            lat: 56.01,
            lng: 92.89,
            battery: 90,
            updatedAt: DateTime.now(),
          ),
          CloudMember(
            userId: 'u2',
            name: 'Елена',
            lat: 56.02,
            lng: 92.90,
            battery: 80,
            updatedAt: DateTime.now(),
          ),
        ],
      );
      SharedPreferences.setMockInitialValues({
        'mf_profile_v1': jsonEncode(
          const FamilyProfile(
            userName: 'Иван',
            familyName: 'Семья',
            inviteCode: 'AB12CD',
            familyId: 'fam-1',
          ).toJson(),
        ),
      });
      final controller = FamilyController(
        cloud: cloud,
        enableDeviceSensors: false,
      );
      await controller.load();
      await controller.syncNow();

      void expectWhite(WidgetTester t, String key, Color bg) {
        final b = t.widget<IconButton>(find.byKey(Key(key)));
        expect(
          b.style!.foregroundColor!.resolve({}),
          Colors.white,
          reason: key,
        );
        expect(b.style!.backgroundColor!.resolve({}), bg, reason: key);
        final icon = b.icon as Icon;
        expect(icon.color, Colors.white, reason: key);
        expect(icon.color, isNot(Colors.black));
        expect(bg, isNot(Colors.white));
      }

      const emerald = Color(0xFF1F8A5B);
      const terracotta = Color(0xFFD96B43);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CallsTab(controller: controller, onOpenInvite: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expectWhite(tester, 'family_call_u2', emerald);
      expectWhite(tester, 'family_video_call_u2', terracotta);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MapTab(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      expectWhite(tester, 'call_u2', emerald);
      expectWhite(tester, 'video_call_u2', terracotta);
      controller.dispose();
    },
  );

  group('Видеозвонок не падает без камеры', () {
    CallService build(
      List<Map<String, dynamic>> attempts, {
      String? camErr = 'Нет разрешения на камеру',
    }) {
      return CallService(
        cloud: _FakeCloud(),
        familyId: () => 'fam-1',
        nameOf: (_) => 'Мария',
        alerts: CallAlertService(),
        micPermission: () async => null,
        cameraPermission: () async => camErr,
        userMediaOpener: (c) async {
          attempts.add(c);
          throw Exception('camera unavailable');
        },
      );
    }

    test('startCall(video: true) при отказе в камере не возвращает ошибку камеры и открывает только звук', () async {
      _mockNativeAlerts();
      final attempts = <Map<String, dynamic>>[];
      final calls = build(attempts);
      final err = await calls.startCall('u2', 'Елена', video: true);
      expect(err, isNot('Нет разрешения на камеру'));
      expect(attempts, isNotEmpty);
      expect(attempts.every((a) => a['video'] == false), isTrue);
      calls.dispose();
    });

    test(
      'при выданном доступе: мягкие constraints → video: true → только звук',
      () async {
        _mockNativeAlerts();
        final attempts = <Map<String, dynamic>>[];
        final calls = build(attempts, camErr: null);
        await calls.startCall('u2', 'Елена', video: true);
        expect(attempts.length, 3);
        expect(attempts[0]['video'], {'facingMode': 'user'});
        expect(attempts[1]['video'], true);
        expect(attempts[2]['video'], false);
        calls.dispose();
      },
    );

    test(
      'accept() при отказе в камере не сбрасывает звонок из-за разрешения',
      () async {
        _mockNativeAlerts();
        final attempts = <Map<String, dynamic>>[];
        final calls = build(attempts);
        await calls.debugHandleSignal(
          CallSignal(
            id: 'sig-x',
            familyId: 'fam-1',
            callId: 'call-x',
            fromUser: 'u-maria',
            toUser: 'me-1',
            type: 'offer',
            payload: jsonEncode({
              'sdp': 'v=0',
              'type': 'offer',
              'video': true,
              'caller_name': 'Мария',
              'peers': [],
            }),
            createdAt: DateTime.now().toUtc(),
          ),
        );
        expect(calls.phase, CallPhase.incoming);
        final err = await calls.accept();
        expect(err, isNot('Нет разрешения на камеру'));
        // Дошли до открытия медиа (а не сбросили звонок на проверке камеры), и только со звуком.
        expect(attempts, isNotEmpty);
        expect(attempts.every((a) => a['video'] == false), isTrue);
        calls.dispose();
      },
    );
  });
}
