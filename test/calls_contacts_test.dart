import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_family/main.dart';
import 'package:my_family/screens/family_widgets.dart';
import 'package:my_family/models/call_log.dart';
import 'package:my_family/models/invite.dart';
import 'package:my_family/services/contacts_service.dart';
import 'package:my_family/state/family_controller.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('call log JSON round trip and labels', () {
    final e = CallLogEntry(
      id: 'c1',
      peerId: 'u1',
      peerName: 'Мама',
      incoming: true,
      outcome: CallOutcome.answered,
      at: DateTime(2026, 12, 21, 18, 45),
      durationSec: 125,
    );
    final back = CallLogEntry.decodeList(CallLogEntry.encodeList([e])).single;
    expect(back.peerName, 'Мама');
    expect(back.incoming, isTrue);
    expect(back.outcome, CallOutcome.answered);
    expect(back.durationSec, 125);
    expect(back.statusLabel, 'Разговор 2 мин 5 с');
    expect(CallLogEntry.decodeList('мусор'), isEmpty);
    final missed = CallLogEntry(
      id: 'c2',
      peerId: 'u1',
      peerName: 'Мама',
      incoming: true,
      outcome: CallOutcome.missed,
      at: DateTime.now(),
    );
    expect(missed.isMissed, isTrue);
    expect(missed.statusLabel, 'Пропущенный');
  });

  test('formatCallWhen: today, yesterday, older', () {
    final now = DateTime(2026, 12, 21, 20, 0);
    expect(
      formatCallWhen(DateTime(2026, 12, 21, 9, 5), now: now),
      'сегодня, 09:05',
    );
    expect(
      formatCallWhen(DateTime(2026, 12, 20, 23, 59), now: now),
      'вчера, 23:59',
    );
    expect(
      formatCallWhen(DateTime(2026, 12, 3, 8, 0), now: now),
      '3 дек, 08:00',
    );
  });

  test('invite text has download link and family code', () {
    final t = buildInviteText(code: 'AB23CD', familyName: 'Ивановы');
    expect(
      t,
      contains('https://github.com/s-ivan72/my-family/releases/latest'),
    );
    expect(t, contains('AB23CD'));
    expect(t, contains('Ивановы'));
  });

  test('phone contacts search by name and digits', () {
    final c = PhoneContactsController()
      ..contacts = const [
        PhoneContact(name: 'Мама', number: '+7 (913) 111-22-33'),
        PhoneContact(name: 'Папа', number: '8 902 444 55 66'),
      ];
    expect(c.search('мам').single.name, 'Мама');
    expect(c.search('44455').single.name, 'Папа');
    expect(c.search('').length, 2);
    expect(c.search('zzz'), isEmpty);
    c.dispose();
  });

  test('controller persists call log', () async {
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();
    expect(controller.callLog, isEmpty);
    SharedPreferences.setMockInitialValues({
      'mf_call_log_v1': CallLogEntry.encodeList([
        CallLogEntry(
          id: 'x',
          peerId: 'u',
          peerName: 'Брат',
          incoming: false,
          outcome: CallOutcome.noAnswer,
          at: DateTime(2026, 12, 20),
        ),
      ]),
    });
    final reloaded = FamilyController(enableDeviceSensors: false);
    await reloaded.load();
    expect(reloaded.callLog.single.peerName, 'Брат');
  });

  testWidgets(
    '7 tabs fit at 360dp, new tabs open, chat index and permission card',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = FamilyController(enableDeviceSensors: false);
      await controller.load();
      await controller.enterDemoFamily();
      await tester.pumpWidget(MyFamilyApp(controller: controller));
      await tester.pumpAndSettle();

      for (final l in [
        'Карта',
        'Чат',
        'Вызовы',
        'Контакты',
        'Пригласить',
        'Зоны',
        'Настройки',
      ]) {
        expect(find.text(l), findsWidgets, reason: l);
      }
      expect(tester.takeException(), isNull);

      // Вызовы: семья на сервере не подключена (демо) – понятное пустое состояние.
      await tester.tap(find.text('Вызовы'));
      await tester.pumpAndSettle();
      expect(find.text('Позвонить семье'), findsOneWidget);
      expect(find.text('История вызовов'), findsOneWidget);
      expect(
        find.textContaining('Семья не подключена к серверу'),
        findsOneWidget,
      );
      expect(find.textContaining('Звонков пока не было'), findsOneWidget);
      expect(controller.chatTabVisible, isFalse);

      // Контакты: нет разрешения – карточка с кнопкой.
      await tester.tap(find.text('Контакты'));
      await tester.pumpAndSettle();
      expect(find.text('Семья'), findsOneWidget);
      expect(find.text('Телефонная книга'), findsOneWidget);
      expect(find.text('Разрешить доступ к контактам'), findsOneWidget);

      // Пригласить: код семьи, кнопка копирования и ссылка на скачивание.
      await tester.tap(find.text('Пригласить').first);
      await tester.pumpAndSettle();
      expect(find.text('Код вашей семьи'), findsOneWidget);
      expect(find.text('DEMO72'), findsOneWidget);
      expect(find.text('Скопировать код'), findsOneWidget);
      expect(find.textContaining('releases/latest'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Чат: вкладка стала видимой.
      await tester.tap(find.text('Чат'));
      await tester.pumpAndSettle();
      expect(controller.chatTabVisible, isTrue);
      await tester.tap(find.text('Карта'));
      await tester.pumpAndSettle();
      expect(controller.chatTabVisible, isFalse);

      // SOS переводит на чат.
      await tester.tap(find.byKey(const Key('sos_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отправить SOS'));
      await tester.pumpAndSettle();
      expect(controller.chatTabVisible, isTrue);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('invite sheet for a contact offers SMS and share', (
    WidgetTester tester,
  ) async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('ru.myfamily.app/native'),
          (call) async {
            calls.add(call);
            return null;
          },
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('ru.myfamily.app/native'),
            null,
          ),
    );
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();
    await controller.enterDemoFamily();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showInviteSheet(
                  context,
                  controller,
                  contact: const PhoneContact(
                    name: 'Мама',
                    number: '+7 913 111-22-33',
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Пригласить: Мама'), findsOneWidget);
    await tester.tap(find.byKey(const Key('invite_sms')));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'sendSms');
    expect((calls.single.arguments as Map)['number'], '+7 913 111-22-33');
    expect((calls.single.arguments as Map)['text'], contains('DEMO72'));
  });
}
