import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../state/family_controller.dart';

/// Ключ фото для участника семьи (id пользователя) или своего профиля.
const String kMyPhotoKey = 'me';

/// Ключ фото для контакта телефонной книги (по цифрам номера).
String phoneContactPhotoKey(String number) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  final tail = digits.length > 10
      ? digits.substring(digits.length - 10)
      : digits;
  return 'tel_$tail';
}

const List<Color> _avatarColors = [
  Color(0xFF2B50AA),
  Color(0xFFD96B43),
  Color(0xFF1F8A5B),
  Color(0xFF7A4FA3),
  Color(0xFF2F7F8F),
  Color(0xFF9A5B2E),
];

Color avatarColorFor(String seed) {
  var h = 0;
  for (final u in seed.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return _avatarColors[h % _avatarColors.length];
}

/// Круглый аватар: фото контакта (если есть файл), иначе цветной круг с первой буквой.
/// При editable — маленький значок камеры и шторка «Фото контакта» по нажатию.
class MemberAvatar extends StatelessWidget {
  const MemberAvatar({
    super.key,
    required this.controller,
    required this.photoKey,
    required this.name,
    this.radius = 20,
    this.editable = false,
    this.ringColor,
    this.fallbackColor,
  });

  final FamilyController? controller;
  final String photoKey;
  final String name;
  final double radius;
  final bool editable;
  final Color? ringColor;
  final Color? fallbackColor;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c == null) return _build(context, null);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => _build(context, c.contactPhotoPath(photoKey)),
    );
  }

  Widget _build(BuildContext context, String? path) {
    final initial = name.trim().isEmpty
        ? '?'
        : name.trim().characters.first.toUpperCase();
    final bg = fallbackColor ?? avatarColorFor(name.isEmpty ? photoKey : name);
    Widget avatar = CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      foregroundColor: Colors.white,
      backgroundImage: path != null ? FileImage(File(path)) : null,
      child: path != null
          ? null
          : Text(
              initial,
              style: TextStyle(
                color: Colors.white,
                fontSize: radius * 0.9,
                fontWeight: FontWeight.bold,
              ),
            ),
    );
    if (ringColor != null) {
      avatar = Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(shape: BoxShape.circle, color: ringColor),
        child: avatar,
      );
    }
    if (!editable || c0 == null) return avatar;
    return GestureDetector(
      key: Key('avatar_edit_$photoKey'),
      onTap: () => showContactPhotoSheet(
        context,
        controller: c0!,
        photoKey: photoKey,
        name: name,
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: EdgeInsets.all(radius >= 28 ? 5 : 3),
              decoration: BoxDecoration(
                color: const Color(0xFF2B50AA),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Icon(
                Icons.photo_camera_rounded,
                color: Colors.white,
                size: radius >= 28 ? 14 : 10,
              ),
            ),
          ),
        ],
      ),
    );
  }

  FamilyController? get c0 => controller;
}

/// Шторка «Фото контакта»: выбрать из галереи / удалить.
Future<void> showContactPhotoSheet(
  BuildContext context, {
  required FamilyController controller,
  required String photoKey,
  required String name,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetCtx) {
      final has = controller.contactPhotoPath(photoKey) != null;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Фото контакта',
                style: Theme.of(sheetCtx).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (name.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(name),
              ),
            ListTile(
              key: const Key('photo_pick'),
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Выбрать фото из галереи'),
              onTap: () async {
                Navigator.of(sheetCtx).pop();
                final err = await controller.pickContactPhoto(photoKey);
                if (err != null) {
                  messenger.showSnackBar(SnackBar(content: Text(err)));
                }
              },
            ),
            if (has)
              ListTile(
                key: const Key('photo_remove'),
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Удалить фото'),
                onTap: () async {
                  Navigator.of(sheetCtx).pop();
                  await controller.removeContactPhoto(photoKey);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
