import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_family/main.dart';
import 'package:my_family/models/family_models.dart';
import 'package:my_family/state/family_controller.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('generateInviteCode produces 6 valid uppercase characters', () {
    final code = generateInviteCode();
    expect(code.length, 6);
    expect(RegExp(r'^[A-Z2-9]{6}$').hasMatch(code), isTrue);
  });

  test(
    'FamilyController persists zones, chat messages, and SOS events',
    () async {
      final controller = FamilyController(enableDeviceSensors: false);
      await controller.load();

      expect(controller.zones.length, 3);
      await controller.enterDemoFamily();
      expect(controller.isInFamily, isTrue);
      expect(controller.profile?.inviteCode, 'DEMO72');

      await controller.addZone(name: 'Дача', radiusMeters: 350);
      expect(controller.zones.any((z) => z.name == 'Дача'), isTrue);

      final initialMsgCount = controller.messages.length;
      await controller.triggerTestZoneEvent(controller.zones.first);
      expect(controller.messages.length, initialMsgCount + 1);
      expect(controller.messages.last.kind, MessageKind.geofence);

      await controller.triggerSos();
      expect(controller.messages.length, initialMsgCount + 2);
      expect(controller.messages.last.kind, MessageKind.sos);
      expect(controller.messages.last.text, contains('СИГНАЛ SOS'));

      // Reload from SharedPreferences to verify persistence
      final reloaded = FamilyController(enableDeviceSensors: false);
      await reloaded.load();
      expect(reloaded.isInFamily, isTrue);
      expect(reloaded.zones.any((z) => z.name == 'Дача'), isTrue);
      expect(reloaded.messages.last.kind, MessageKind.sos);
    },
  );

  testWidgets('Onboarding quick entry opens main shell and SOS dialog works', (
    WidgetTester tester,
  ) async {
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();

    await tester.pumpWidget(MyFamilyApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('Моя семья'), findsOneWidget);
    expect(
      find.text('Посмотреть демо-семью (без регистрации)'),
      findsOneWidget,
    );

    final quickBtn = find.text('Посмотреть демо-семью (без регистрации)');
    await tester.ensureVisible(quickBtn);
    await tester.pumpAndSettle();
    await tester.tap(quickBtn);
    await tester.pumpAndSettle();

    // Main shell with SOS button and navigation tabs
    expect(find.byKey(const Key('sos_button')), findsOneWidget);
    expect(find.text('Карта'), findsOneWidget);
    expect(find.text('Вызовы'), findsOneWidget);
    expect(find.text('Контакты'), findsOneWidget);
    expect(find.text('Чат'), findsOneWidget);

    // Tap SOS and confirm dialog
    await tester.tap(find.byKey(const Key('sos_button')));
    await tester.pumpAndSettle();
    expect(find.text('Отправить сигнал SOS?'), findsOneWidget);

    await tester.tap(find.text('Отправить SOS'));
    await tester.pumpAndSettle();

    expect(controller.messages.last.kind, MessageKind.sos);
  });

  testWidgets('Senior simple mode toggle updates settings', (
    WidgetTester tester,
  ) async {
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();
    await controller.enterDemoFamily();

    await tester.pumpWidget(MyFamilyApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drawer_settings')));
    await tester.pumpAndSettle();

    expect(controller.settings.seniorSimpleMode, isFalse);
    await tester.tap(find.text('Простой режим (крупный шрифт)'));
    await tester.pumpAndSettle();
    expect(controller.settings.seniorSimpleMode, isTrue);
  });

  testWidgets('Map layer switcher changes and persists layer', (
    WidgetTester tester,
  ) async {
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();
    await controller.enterDemoFamily();

    await tester.pumpWidget(MyFamilyApp(controller: controller));
    await tester.pumpAndSettle();
    expect(controller.settings.mapLayer, MapLayerType.scheme);

    await tester.tap(find.byKey(const Key('map_layers_button')));
    await tester.pumpAndSettle();
    expect(find.text('Спутник'), findsOneWidget);
    expect(find.text('Гибрид'), findsOneWidget);
    await tester.tap(find.text('Гибрид'));
    await tester.pumpAndSettle();
    expect(controller.settings.mapLayer, MapLayerType.hybrid);
    expect(MapLayerType.hybrid.tileUrls.length, 3);

    final reloaded = FamilyController(enableDeviceSensors: false);
    await reloaded.load();
    expect(reloaded.settings.mapLayer, MapLayerType.hybrid);
  });

  testWidgets('Zoom buttons and extra layers on the map', (
    WidgetTester tester,
  ) async {
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();
    await controller.enterDemoFamily();

    await tester.pumpWidget(MyFamilyApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('map_zoom_in')), findsOneWidget);
    expect(find.byKey(const Key('map_zoom_out')), findsOneWidget);
    await tester.tap(find.byKey(const Key('map_zoom_in')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('map_zoom_out')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('map_layers_button')));
    await tester.pumpAndSettle();
    for (final t in ['Топо', 'Вело', 'Улицы']) {
      expect(find.text(t), findsOneWidget);
    }
    await tester.tap(find.text('Топо'));
    await tester.pumpAndSettle();
    expect(controller.settings.mapLayer, MapLayerType.topo);
    expect(find.textContaining('OpenTopoMap'), findsOneWidget);
  });

  testWidgets('Fullscreen map button expands and collapses the map', (
    WidgetTester tester,
  ) async {
    final controller = FamilyController(enableDeviceSensors: false);
    await controller.load();
    await controller.enterDemoFamily();

    await tester.pumpWidget(MyFamilyApp(controller: controller));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const Key('map_fullscreen_toggle'));
    expect(toggle, findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byKey(const Key('sos_button')), findsOneWidget);

    final normalMapRect = tester.getRect(find.byType(FlutterMap));
    final normalScreen = tester.getRect(find.byType(MaterialApp));
    expect(normalMapRect.height, lessThan(normalScreen.height * 0.7));
    final mapElementBefore = tester.element(find.byType(FlutterMap));

    // Разворачиваем: шапка, нижняя навигация и список участников скрыты.
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen_exit_rounded), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const Key('sos_button')), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(toggle, findsOneWidget);
    // Та же карта, а не созданная заново: положение камеры сохраняется.
    expect(
      identical(tester.element(find.byType(FlutterMap)), mapElementBefore),
      isTrue,
    );
    final fullMapRect = tester.getRect(find.byType(FlutterMap));
    expect(fullMapRect.height, greaterThan(normalMapRect.height));
    expect(fullMapRect.width, greaterThan(normalMapRect.width));
    expect(fullMapRect.height, greaterThan(normalScreen.height * 0.85));

    // Сворачиваем той же кнопкой: прежняя раскладка возвращается.
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byKey(const Key('sos_button')), findsOneWidget);
    expect(
      identical(tester.element(find.byType(FlutterMap)), mapElementBefore),
      isTrue,
    );
    expect(tester.getRect(find.byType(FlutterMap)), normalMapRect);
  });
}
