import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_family/main.dart';
import 'package:my_family/screens/family_widgets.dart';
import 'package:my_family/screens/subscription_screen.dart';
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
    '4 tabs (Карта, Чат, Вызовы, Контакты) at 360dp, drawer, invite from contacts, chat index 1 and SOS',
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

      // Внизу ровно 4 вкладки в обычной NavigationBar, без прокрутки.
      final bar = find.byType(NavigationBar);
      expect(bar, findsOneWidget);
      expect(find.byType(NavigationDestination), findsNWidgets(4));
      for (final l in ['Карта', 'Вызовы', 'Контакты', 'Чат']) {
        expect(
          find.descendant(of: bar, matching: find.text(l)),
          findsOneWidget,
          reason: l,
        );
      }
      // Порядок слева направо: Карта, Чат, Вызовы, Контакты.
      double dx(String l) =>
          tester.getCenter(find.descendant(of: bar, matching: find.text(l))).dx;
      expect(dx('Карта') < dx('Чат'), isTrue);
      expect(dx('Чат') < dx('Вызовы'), isTrue);
      expect(dx('Вызовы') < dx('Контакты'), isTrue);
      expect(tester.widget<NavigationBar>(bar).selectedIndex, 0);
      for (final l in ['Зоны', 'Настройки', 'Пригласить']) {
        expect(
          find.descendant(of: bar, matching: find.text(l)),
          findsNothing,
          reason: l,
        );
      }
      expect(
        find.descendant(of: bar, matching: find.byType(Scrollable)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      // Вызовы: семья на сервере не подключена (демо) – понятное пустое состояние.
      await tester.tap(find.descendant(of: bar, matching: find.text('Вызовы')));
      await tester.pumpAndSettle();
      expect(find.text('Позвонить семье'), findsOneWidget);
      expect(find.text('История вызовов'), findsOneWidget);
      expect(
        find.textContaining('Семья не подключена к серверу'),
        findsOneWidget,
      );
      expect(find.textContaining('Звонков пока не было'), findsOneWidget);
      expect(controller.chatTabVisible, isFalse);

      // Контакты: нет разрешения – карточка с кнопкой и кнопка «Пригласить в семью».
      await tester.tap(
        find.descendant(of: bar, matching: find.text('Контакты')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Семья'), findsOneWidget);
      expect(find.text('Телефонная книга'), findsOneWidget);
      expect(find.text('Разрешить доступ к контактам'), findsOneWidget);
      expect(find.byKey(const Key('contacts_invite_button')), findsOneWidget);

      // «Пригласить» открывается отдельным экраном из Контактов.
      await tester.tap(find.byKey(const Key('contacts_invite_button')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Пригласить'), findsOneWidget);
      expect(find.text('Код вашей семьи'), findsOneWidget);
      expect(find.text('DEMO72'), findsOneWidget);
      expect(find.text('Скопировать код'), findsOneWidget);
      expect(find.textContaining('releases/latest'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);

      // Боковое меню: шапка профиля и три пункта.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('main_drawer')), findsOneWidget);
      expect(find.text('Иван'), findsOneWidget);
      expect(find.text('Код семьи: DEMO72'), findsOneWidget);
      expect(find.text('Зоны'), findsOneWidget);
      expect(find.text('Настройки'), findsOneWidget);
      expect(find.text('Пригласить в семью'), findsWidgets);
      expect(find.text('Тариф и подписка'), findsOneWidget);

      await tester.tap(find.byKey(const Key('drawer_zones')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Геозоны'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer_settings')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Настройки'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer_invite')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Пригласить'), findsOneWidget);
      expect(find.text('Код вашей семьи'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer_plan')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Семейная подписка'), findsOneWidget);
      expect(find.text('В семье сейчас: 1 из 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('subscription_ok')));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);

      // «Чат» (индекс 1): вкладка стала видимой.
      await tester.tap(find.descendant(of: bar, matching: find.text('Чат')));
      await tester.pumpAndSettle();
      expect(controller.chatTabVisible, isTrue);
      expect(tester.widget<NavigationBar>(bar).selectedIndex, 1);
      await tester.tap(find.descendant(of: bar, matching: find.text('Карта')));
      await tester.pumpAndSettle();
      expect(controller.chatTabVisible, isFalse);

      // SOS переводит на чат (индекс 1).
      await tester.tap(find.byKey(const Key('sos_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Отправить SOS'));
      await tester.pumpAndSettle();
      expect(controller.chatTabVisible, isTrue);
      expect(tester.widget<NavigationBar>(bar).selectedIndex, 1);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  test('free plan limit is 2 real members', () {
    expect(kFreeFamilyMemberLimit, 2);
    expect(isAtFreeLimit(1), isFalse);
    expect(isAtFreeLimit(2), isTrue);
    expect(isOverFreeLimit(2), isFalse);
    expect(isOverFreeLimit(3), isTrue);
  });

  test('demo family has one real member and is not at the limit', () async {
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();
    await controller.enterDemoFamily();
    expect(controller.realMemberCount, 1);
    expect(controller.isFamilyAtFreeLimit, isFalse);
  });

  for (final n in [2, 3]) {
    testWidgets('subscription screen with $n members', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 2000 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SubscriptionScreen(memberCount: n)),
        ),
      );
      expect(find.text('Семейная подписка'), findsOneWidget);
      expect(find.text('Бесплатный (до 2 участников)'), findsOneWidget);
      expect(find.text('В семье сейчас: $n из 2'), findsOneWidget);
      expect(find.text('Семейный (3 и более участников)'), findsOneWidget);
      expect(find.text('Бесплатно для 2 участников'), findsOneWidget);
      expect(
        find.text('Оплата и управление подпиской работают через RuStore Pay.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('buy_monthly_button')), findsOneWidget);
      expect(find.byKey(const Key('buy_yearly_button')), findsOneWidget);
      expect(find.byKey(const Key('restore_subscription_button')), findsOneWidget);
      expect(find.text('Закрыть'), findsOneWidget);
      expect(
        find.textContaining('больше 2 участников'),
        n > 2 ? findsOneWidget : findsNothing,
      );
    });
  }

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
