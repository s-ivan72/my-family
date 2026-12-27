import 'package:flutter_rustore_pay/model/ru_store_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_family/screens/home_shell.dart';
import 'package:my_family/screens/invite_tab.dart';
import 'package:my_family/screens/subscription_screen.dart';
import 'package:my_family/services/cloud_service.dart';
import 'package:my_family/services/contacts_service.dart';
import 'package:my_family/services/subscription_service.dart';
import 'package:my_family/state/family_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRuStoreGateway implements RuStorePayGateway {
  bool installed = true;
  bool? authorized = true;
  int openAuthCalls = 0;
  List<SubscriptionPurchaseInfo> purchases = [];
  Object? getPurchasesError;
  Object? purchaseError;
  String? lastPurchasedProductId;

  @override
  Future<bool> isRuStoreInstalled() async => installed;

  @override
  Future<bool?> isUserAuthorized() async => authorized;

  @override
  Future<void> openRuStoreAuthorization() async {
    openAuthCalls++;
    authorized = true;
  }

  @override
  Future<List<SubscriptionPurchaseInfo>> getSubscriptionPurchases() async {
    if (getPurchasesError != null) throw getPurchasesError!;
    return purchases;
  }

  @override
  Future<String> purchase(String productId) async {
    if (purchaseError != null) throw purchaseError!;
    lastPurchasedProductId = productId;
    purchases = [
      SubscriptionPurchaseInfo(
        productId: productId,
        isActive: true,
        expiresAt: DateTime(2027, 12, 27),
      ),
    ];
    return productId;
  }
}

class _FakeSyncedCloud implements CloudService {
  _FakeSyncedCloud({required this.fakeMembers});

  final List<CloudMember> fakeMembers;

  @override
  String get userId => 'u1';

  @override
  Future<CloudFamily> createFamily(String familyName, String userName) async =>
      CloudFamily(id: 'fam-1', name: familyName, inviteCode: 'ABC123');

  @override
  Future<List<CloudMember>> fetchMembers(String familyId) async => fakeMembers;

  @override
  Future<List<CloudMessage>> fetchMessages(String familyId) async => const [];

  @override
  Future<void> ensureSignedIn() async {}

  @override
  Future<void> pushLocation({
    required String familyId,
    required double lat,
    required double lng,
    int? battery,
  }) async {}

  @override
  Future<DateTime> serverTime() async => DateTime(2026, 12, 27);

  @override
  Future<List<CallSignal>> fetchSignals(String familyId, DateTime since) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Limit rules', () {
    test('free plan allows up to 2 real members and blocks 3rd without subscription', () {
      expect(kFreeFamilyMemberLimit, 2);
      expect(
        canAddFamilyMember(realMembers: 1, hasActiveSubscription: false),
        isTrue,
      );
      expect(
        canAddFamilyMember(realMembers: 2, hasActiveSubscription: false),
        isFalse,
      );
      expect(
        canAddFamilyMember(realMembers: 3, hasActiveSubscription: false),
        isFalse,
      );
    });

    test('active subscription lifts the 2-member limit', () {
      expect(
        canAddFamilyMember(realMembers: 2, hasActiveSubscription: true),
        isTrue,
      );
      expect(
        canAddFamilyMember(realMembers: 5, hasActiveSubscription: true),
        isTrue,
      );
    });

    test('demo members are not counted toward the free limit', () async {
      final gw = _FakeRuStoreGateway();
      final subs = SubscriptionService(gateway: gw);
      final controller = FamilyController(
        enableDeviceSensors: false,
        subscriptions: subs,
      );
      await controller.load();
      await controller.enterDemoFamily();
      expect(controller.members.length, greaterThan(2));
      expect(controller.realMemberCount, 1);
      expect(controller.isFamilyAtFreeLimit, isFalse);
      expect(controller.isAddingMemberBlocked, isFalse);
    });
  });

  group('SubscriptionService with RuStore Pay gateway', () {
    test('when RuStore is not installed, paid tier stays locked and error is in Russian', () async {
      final gw = _FakeRuStoreGateway()..installed = false;
      final subs = SubscriptionService(gateway: gw);

      final check = await subs.refresh();
      expect(check, SubCheckResult.unavailable);
      expect(subs.isActive, isFalse);

      final buyRes = await subs.buy(kFamilyMonthlyProductId);
      expect(buyRes.ok, isFalse);
      expect(buyRes.message, contains('RuStore'));
      expect(subs.isActive, isFalse);
      expect(subs.lastMessageIsError, isTrue);

      final restoreRes = await subs.restore();
      expect(restoreRes.ok, isFalse);
      expect(restoreRes.message, contains('RuStore'));
      expect(subs.isActive, isFalse);
    });

    test('network error during purchase keeps paid tier locked and explains in Russian', () async {
      final gw = _FakeRuStoreGateway()
        ..purchaseError = const RuStorePaymentNetworkException('no net');
      final subs = SubscriptionService(gateway: gw);

      final res = await subs.buy(kFamilyYearlyProductId);
      expect(res.ok, isFalse);
      expect(res.message, contains('Нет связи с RuStore'));
      expect(subs.isActive, isFalse);
    });

    test('cancelled purchase returns clear message and keeps paid tier locked', () async {
      final gw = _FakeRuStoreGateway()
        ..purchaseError = const RuStorePurchaseCancelledException(message: 'cancelled');
      final subs = SubscriptionService(gateway: gw);

      final res = await subs.buy(kFamilyMonthlyProductId);
      expect(res.ok, isFalse);
      expect(res.message, 'Оплата отменена.');
      expect(subs.isActive, isFalse);
    });

    test('successful monthly and yearly purchase activates subscription and caches state', () async {
      final gw = _FakeRuStoreGateway();
      final subs = SubscriptionService(
        gateway: gw,
        clock: () => DateTime(2026, 12, 27),
      );

      final monthly = await subs.buy(kFamilyMonthlyProductId);
      expect(monthly.ok, isTrue);
      expect(subs.isActive, isTrue);
      expect(subs.activeProductId, kFamilyMonthlyProductId);
      expect(subs.activePlanTitle, contains('199'));

      // Reload from SharedPreferences cache on a new instance
      final subs2 = SubscriptionService(
        gateway: _FakeRuStoreGateway()..installed = false,
        clock: () => DateTime(2026, 12, 28),
      );
      await subs2.loadCache();
      expect(subs2.isActive, isTrue);
      expect(subs2.activeProductId, kFamilyMonthlyProductId);

      // Expired cache (past expiresAt + 1 day) is treated as inactive
      final subsExpired = SubscriptionService(
        gateway: _FakeRuStoreGateway()..installed = false,
        clock: () => DateTime(2027, 12, 30),
      );
      await subsExpired.loadCache();
      expect(subsExpired.isActive, isFalse);

      // Yearly purchase
      final yearly = await subs.buy(kFamilyYearlyProductId);
      expect(yearly.ok, isTrue);
      expect(subs.activeProductId, kFamilyYearlyProductId);
      expect(subs.activePlanTitle, contains('1 490'));
    });

    test('restore detects already purchased active subscription', () async {
      final gw = _FakeRuStoreGateway()
        ..purchases = [
          SubscriptionPurchaseInfo(
            productId: kFamilyYearlyProductId,
            isActive: true,
            expiresAt: DateTime(2027, 12, 27),
          ),
        ];
      final subs = SubscriptionService(
        gateway: gw,
        clock: () => DateTime(2026, 12, 27),
      );

      expect(subs.isActive, isFalse);
      final res = await subs.restore();
      expect(res.ok, isTrue);
      expect(subs.isActive, isTrue);
      expect(subs.activeProductId, kFamilyYearlyProductId);
    });
  });

  group('SubscriptionScreen and HomeShell limit enforcement', () {
    testWidgets('SubscriptionScreen shows both plans and Russian error when RuStore unavailable', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gw = _FakeRuStoreGateway()..installed = false;
      final subs = SubscriptionService(gateway: gw);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SubscriptionScreen(memberCount: 2, subscriptions: subs),
          ),
        ),
      );

      expect(find.text('199 ₽ / мес'), findsOneWidget);
      expect(find.textContaining('1 490 ₽ / год'), findsOneWidget);
      expect(find.byKey(const Key('buy_monthly_button')), findsOneWidget);
      expect(find.byKey(const Key('buy_yearly_button')), findsOneWidget);
      expect(find.byKey(const Key('restore_subscription_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('buy_monthly_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('subscription_feedback')), findsOneWidget);
      expect(find.textContaining('RuStore не установлен'), findsOneWidget);
      expect(subs.isActive, isFalse);
      expect(find.byKey(const Key('subscription_active_badge')), findsNothing);
    });

    testWidgets('SubscriptionScreen activates plan after successful purchase', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final gw = _FakeRuStoreGateway();
      final subs = SubscriptionService(
        gateway: gw,
        clock: () => DateTime(2026, 12, 27),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SubscriptionScreen(memberCount: 2, subscriptions: subs),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('buy_yearly_button')));
      await tester.pumpAndSettle();

      expect(subs.isActive, isTrue);
      expect(find.byKey(const Key('subscription_active_badge')), findsOneWidget);
      expect(find.textContaining('1 490'), findsWidgets);
      expect(find.text('В семье сейчас: 2 (без ограничений)'), findsOneWidget);
    });

    testWidgets('synced family with 2 real members blocks inviting 3rd without subscription and routes to SubscriptionScreen', (
      tester,
    ) async {
      final cloud = _FakeSyncedCloud(
        fakeMembers: [
          CloudMember(
            userId: 'u1',
            name: 'Иван',
            lat: 56.0,
            lng: 92.8,
            battery: 90,
            updatedAt: DateTime(2026, 12, 27),
          ),
          CloudMember(
            userId: 'u2',
            name: 'Мария',
            lat: 56.01,
            lng: 92.85,
            battery: 85,
            updatedAt: DateTime(2026, 12, 27),
          ),
        ],
      );
      final gw = _FakeRuStoreGateway();
      final subs = SubscriptionService(
        gateway: gw,
        clock: () => DateTime(2026, 12, 27),
      );
      final controller = FamilyController(
        enableDeviceSensors: false,
        cloud: cloud,
        subscriptions: subs,
      );
      await controller.load();
      await controller.createFamily(familyName: 'Семья', userName: 'Иван');
      await tester.pump(const Duration(milliseconds: 50));
      await controller.syncNow();

      expect(controller.realMemberCount, 2);
      expect(controller.isAddingMemberBlocked, isTrue);

      await tester.pumpWidget(
        MaterialApp(home: HomeShell(controller: controller)),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Переходим на вкладку Контакты (индекс 3) и жмём «Пригласить в семью».
      await tester.tap(find.text('Контакты'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('contacts_invite_button')));
      await tester.pump(const Duration(milliseconds: 300));

      // Должен открыться диалог лимита БЕЗ кнопки «Продолжить».
      expect(find.byKey(const Key('limit_dialog')), findsOneWidget);
      expect(find.byKey(const Key('limit_continue')), findsNothing);
      expect(find.byKey(const Key('limit_open_plan')), findsOneWidget);

      // Нажимаем «Оформить подписку» -> попадаем на экран подписки.
      await tester.tap(find.byKey(const Key('limit_open_plan')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('subscription_header')), findsOneWidget);

      // Оформляем подписку -> лимит снимается.
      await tester.tap(find.byKey(const Key('buy_monthly_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(controller.hasActiveSubscription, isTrue);
      expect(controller.isAddingMemberBlocked, isFalse);

      // Возвращаемся и снова жмём «Пригласить в семью» -> открывается экран приглашения.
      await tester.tap(find.byKey(const Key('subscription_ok')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('contacts_invite_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('limit_dialog')), findsNothing);
      expect(find.byKey(const Key('invite_code_text')), findsOneWidget);

      controller.dispose();
    });

    testWidgets('InviteTab directly locks invite controls when blocked', (
      tester,
    ) async {
      final cloud = _FakeSyncedCloud(
        fakeMembers: [
          CloudMember(
            userId: 'u1',
            name: 'Иван',
            lat: 56.0,
            lng: 92.8,
            battery: 90,
            updatedAt: DateTime(2026, 12, 27),
          ),
          CloudMember(
            userId: 'u2',
            name: 'Мария',
            lat: 56.01,
            lng: 92.85,
            battery: 85,
            updatedAt: DateTime(2026, 12, 27),
          ),
        ],
      );
      final subs = SubscriptionService(gateway: _FakeRuStoreGateway());
      final controller = FamilyController(
        enableDeviceSensors: false,
        cloud: cloud,
        subscriptions: subs,
      );
      await controller.load();
      await controller.createFamily(familyName: 'Семья', userName: 'Иван');
      await tester.pump(const Duration(milliseconds: 50));
      await controller.syncNow();

      var openedPlan = false;
      final contacts = PhoneContactsController();
      addTearDown(contacts.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InviteTab(
              controller: controller,
              contacts: contacts,
              onOpenPlan: () => openedPlan = true,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('invite_limit_banner')), findsOneWidget);
      expect(find.byKey(const Key('invite_code_text')), findsNothing);
      await tester.tap(find.byKey(const Key('invite_open_plan_button')));
      await tester.pump();
      expect(openedPlan, isTrue);

      controller.dispose();
    });
  });
}
