import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_family/screens/member_avatar.dart';
import 'package:my_family/services/contacts_service.dart';
import 'package:my_family/state/family_controller.dart';

// Минимальный валидный PNG 1×1.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

File _tmpPhoto(Directory dir, String name) {
  final f = File('${dir.path}/$name.png');
  f.writeAsBytesSync(_png);
  return f;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('mf_photos');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test(
    'setContactPhoto / removeContactPhoto сохраняют и удаляют фото',
    () async {
      final c = FamilyController(enableDeviceSensors: false);
      await c.load();
      final f = _tmpPhoto(dir, 'u2');

      expect(c.contactPhotoPath('u2'), isNull);
      await c.setContactPhoto('u2', f.path);
      expect(c.contactPhotoPath('u2'), f.path);

      // Переживает перезапуск приложения (SharedPreferences).
      final c2 = FamilyController(enableDeviceSensors: false);
      await c2.load();
      expect(c2.contactPhotoPath('u2'), f.path);

      await c.removeContactPhoto('u2');
      expect(c.contactPhotoPath('u2'), isNull);
      expect(f.existsSync(), isFalse);
      final c3 = FamilyController(enableDeviceSensors: false);
      await c3.load();
      expect(c3.contactPhotoPath('u2'), isNull);

      c.dispose();
      c2.dispose();
      c3.dispose();
    },
  );

  test(
    'если файл фото пропал — возвращается null (буква вместо фото)',
    () async {
      final c = FamilyController(enableDeviceSensors: false);
      await c.load();
      final f = _tmpPhoto(dir, 'gone');
      await c.setContactPhoto('u9', f.path);
      f.deleteSync();
      expect(c.contactPhotoPath('u9'), isNull);
      c.dispose();
    },
  );

  test('pickContactPhoto: выбор, отмена и ошибка', () async {
    final c = FamilyController(enableDeviceSensors: false);
    await c.load();
    final f = _tmpPhoto(dir, 'pick');
    String? answer = f.path;
    c.photoPicker = (key) async => answer;

    expect(
      await c.pickContactPhoto(phoneContactPhotoKey('+7 (900) 123-45-67')),
      isNull,
    );
    expect(c.contactPhotoPath('tel_9001234567'), f.path);

    answer = null; // пользователь закрыл галерею
    expect(await c.pickContactPhoto('u3'), isNull);
    expect(c.contactPhotoPath('u3'), isNull);

    c.photoPicker = (key) async => throw PlatformException(
      code: 'photo_failed',
      message: 'Не удалось обработать фото',
    );
    expect(await c.pickContactPhoto('u3'), 'Не удалось обработать фото');
    c.dispose();
  });

  test(
    'NativeBridge.pickAvatarPhoto вызывает pickAvatarPhoto с contactKey',
    () async {
      const channel = MethodChannel('ru.myfamily.app/native');
      MethodCall? seen;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            seen = call;
            return '/data/avatars/u2_1.jpg';
          });
      final path = await NativeBridge.pickAvatarPhoto('u2');
      expect(path, '/data/avatars/u2_1.jpg');
      expect(seen!.method, 'pickAvatarPhoto');
      expect((seen!.arguments as Map)['contactKey'], 'u2');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    },
  );

  testWidgets(
    'MemberAvatar: буква без фото, фото после выбора, шторка «Фото контакта»',
    (tester) async {
      final c = FamilyController(enableDeviceSensors: false);
      await c.load();
      final f = _tmpPhoto(dir, 'ui');
      c.photoPicker = (key) async => f.path;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: MemberAvatar(
                controller: c,
                photoKey: 'u2',
                name: 'Елена',
                editable: true,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Е'), findsOneWidget);
      expect(
        tester.widget<CircleAvatar>(find.byType(CircleAvatar)).backgroundImage,
        isNull,
      );

      await tester.tap(find.byKey(const Key('avatar_edit_u2')));
      await tester.pumpAndSettle();
      expect(find.text('Фото контакта'), findsOneWidget);
      expect(find.byKey(const Key('photo_remove')), findsNothing);

      await tester.tap(find.byKey(const Key('photo_pick')));
      await tester.pumpAndSettle();
      expect(c.contactPhotoPath('u2'), f.path);
      expect(find.text('Е'), findsNothing);
      final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
      expect(avatar.backgroundImage, isA<FileImage>());

      // Теперь в шторке есть «Удалить фото».
      await tester.tap(find.byKey(const Key('avatar_edit_u2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('photo_remove')), findsOneWidget);
      await tester.tap(find.byKey(const Key('photo_remove')));
      await tester.pumpAndSettle();
      expect(c.contactPhotoPath('u2'), isNull);
      expect(find.text('Е'), findsOneWidget);
      c.dispose();
    },
  );
}
