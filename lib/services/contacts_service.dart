import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

class PhoneContact {
  const PhoneContact({required this.name, required this.number});

  final String name;
  final String number;

  /// Только цифры номера, для поиска.
  String get digits => number.replaceAll(RegExp(r'\D'), '');
}

enum ContactsAccess { unknown, granted, denied, permanentlyDenied }

/// Нативный мост Android (MainActivity.kt): чтение телефонной книги, SMS, «Поделиться».
class NativeBridge {
  static const _channel = MethodChannel('ru.myfamily.app/native');

  static Future<List<PhoneContact>> readContacts() async {
    final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'getContacts',
    );
    return [
      for (final m in raw ?? const <Map<Object?, Object?>>[])
        PhoneContact(
          name: (m['name'] as String?) ?? '',
          number: (m['number'] as String?) ?? '',
        ),
    ];
  }

  /// Системный выбор фото из галереи: масштабирует до 256×256 (квадрат),
  /// сохраняет в приватную папку приложения. Возвращает путь к файлу или null при отмене.
  static Future<String?> pickAvatarPhoto(String contactKey) async {
    return _channel.invokeMethod<String>('pickAvatarPhoto', {
      'contactKey': contactKey,
    });
  }

  /// Открывает стандартное приложение SMS с номером и текстом. Возвращает текст ошибки или null.
  static Future<String?> sendSms(String number, String text) async {
    try {
      await _channel.invokeMethod<void>('sendSms', {
        'number': number,
        'text': text,
      });
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Не удалось открыть SMS';
    } on MissingPluginException {
      return 'Отправка SMS доступна только на Android';
    }
  }

  /// Открывает системное меню «Поделиться» (WhatsApp, Telegram, почта и т. д.).
  static Future<String?> shareText(String text) async {
    try {
      await _channel.invokeMethod<void>('shareText', {'text': text});
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Не удалось открыть «Поделиться»';
    } on MissingPluginException {
      return '«Поделиться» доступно только на Android';
    }
  }
}

/// Разрешение READ_CONTACTS и список контактов телефона (общий для вкладок «Контакты» и «Пригласить»).
class PhoneContactsController extends ChangeNotifier
    with WidgetsBindingObserver {
  ContactsAccess access = ContactsAccess.unknown;
  List<PhoneContact> contacts = const [];
  bool loading = false;
  String? error;
  bool _started = false;
  bool _disposed = false;

  bool get granted => access == ContactsAccess.granted;

  /// Проверяет текущее состояние разрешения БЕЗ показа диалога.
  Future<void> init() async {
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addObserver(this);
    }
    await refreshStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Вернулись из системных настроек: разрешение могли выдать.
    if (state == AppLifecycleState.resumed) {
      refreshStatus();
    }
  }

  Future<void> refreshStatus() async {
    try {
      final s = await Permission.contacts.status;
      await _apply(s);
    } catch (_) {
      // Платформа без плагина (тесты): оставляем «неизвестно».
    }
  }

  /// Показывает системный диалог разрешения.
  Future<void> request() async {
    try {
      final s = await Permission.contacts.request();
      await _apply(s);
    } catch (e) {
      error = 'Не удалось запросить разрешение';
      _notify();
    }
  }

  Future<void> openSettings() async {
    try {
      await openAppSettings();
    } catch (_) {}
  }

  Future<void> _apply(PermissionStatus s) async {
    final before = access;
    if (s.isGranted || s.isLimited) {
      access = ContactsAccess.granted;
    } else if (s.isPermanentlyDenied) {
      access = ContactsAccess.permanentlyDenied;
    } else {
      access = ContactsAccess.denied;
    }
    _notify();
    if (granted && (before != ContactsAccess.granted || contacts.isEmpty)) {
      await reload();
    }
  }

  Future<void> reload() async {
    if (loading) return;
    loading = true;
    error = null;
    _notify();
    try {
      contacts = await NativeBridge.readContacts();
    } on PlatformException catch (e) {
      error = e.message ?? 'Не удалось прочитать контакты';
    } catch (_) {
      error = 'Не удалось прочитать контакты';
    }
    loading = false;
    _notify();
  }

  List<PhoneContact> search(String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return contacts;
    final qDigits = query.replaceAll(RegExp(r'\D'), '');
    return contacts.where((c) {
      if (c.name.toLowerCase().contains(query)) return true;
      return qDigits.isNotEmpty && c.digits.contains(qDigits);
    }).toList();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
