import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Мелодия, вибрация, гудки и уведомление о звонке на заблокированном экране.
/// Нативная часть: MainActivity.kt / CallAlertManager.kt (канал ru.myfamily.app/call_alert).
class CallAlertService extends ChangeNotifier {
  CallAlertService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('ru.myfamily.app/call_alert');

  static const defaultRingtoneTitle = 'Системная мелодия телефона';
  static const _kUri = 'mf_ringtone_uri';
  static const _kTitle = 'mf_ringtone_title';
  static const _previewLength = Duration(seconds: 8);

  final MethodChannel _channel;

  String? _ringtoneUri;
  String _ringtoneTitle = defaultRingtoneTitle;
  bool _previewing = false;
  Timer? _previewTimer;

  /// Вызывается, когда в уведомлении нажали «Принять» ('accept') или «Сбросить» ('decline').
  void Function(String action)? onCallAction;

  /// Выбранная мелодия: путь к файлу или content://. null = системная мелодия телефона.
  String? get ringtoneUri => _ringtoneUri;
  String get ringtoneTitle => _ringtoneTitle;
  bool get hasCustomRingtone => _ringtoneUri != null;
  bool get previewing => _previewing;

  /// Читает сохранённую мелодию и подключается к действиям из уведомления.
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final uri = prefs.getString(_kUri);
    _ringtoneUri = (uri == null || uri.isEmpty) ? null : uri;
    _ringtoneTitle = _ringtoneUri == null
        ? defaultRingtoneTitle
        : (prefs.getString(_kTitle) ?? 'Своя мелодия');
    notifyListeners();
  }

  /// Принимает «Принять»/«Сбросить» из уведомления (и те, что пришли, пока Flutter запускался).
  Future<void> init() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'callAction') {
        final a = call.arguments as String?;
        if (a != null) onCallAction?.call(a);
      }
      return null;
    });
    try {
      final pending = await _channel.invokeMethod<String>(
        'getPendingCallAction',
      );
      if (pending != null) onCallAction?.call(pending);
    } catch (_) {}
  }

  Future<void> _invoke(String method, [Object? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Не Android (или тесты): звуков нет.
    } catch (_) {}
  }

  // ---------- звонок ----------

  Future<void> startIncomingRing(String callerName, {bool isVideo = false}) =>
      _invoke('startIncomingRing', {
        'callerName': callerName,
        'ringtoneUri': _ringtoneUri,
        'isVideo': isVideo,
      });

  Future<void> startOutgoingTone() => _invoke('startOutgoingTone');

  Future<void> stopAll() {
    _previewTimer?.cancel();
    if (_previewing) {
      _previewing = false;
      notifyListeners();
    }
    return _invoke('stopAll');
  }

  Future<void> openBatterySettings() => _invoke('openBatterySettings');

  // ---------- выбор мелодии ----------

  Future<void> _setRingtone(String? uri, String title) async {
    _ringtoneUri = uri;
    _ringtoneTitle = uri == null ? defaultRingtoneTitle : title;
    final prefs = await SharedPreferences.getInstance();
    if (uri == null) {
      await prefs.remove(_kUri);
      await prefs.remove(_kTitle);
    } else {
      await prefs.setString(_kUri, uri);
      await prefs.setString(_kTitle, title);
    }
    notifyListeners();
  }

  Future<bool> _pick(String method, [Object? args]) async {
    await stopPreview();
    try {
      final m = await _channel.invokeMapMethod<String, Object?>(method, args);
      if (m == null) return false;
      final uri = m['uri'] as String?;
      if (uri == null || uri.isEmpty) return false;
      await _setRingtone(uri, (m['title'] as String?) ?? 'Своя мелодия');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Системный выбор мелодии. true, если выбрали.
  Future<bool> pickSystemRingtone() =>
      _pick('pickSystemRingtone', {'currentUri': _ringtoneUri});

  /// Выбор своего аудиофайла (MP3 и др.): копируется внутрь приложения.
  Future<bool> pickAudioFile() => _pick('pickAudioFile');

  Future<void> resetRingtone() async {
    await stopPreview();
    await _setRingtone(null, defaultRingtoneTitle);
  }

  Future<void> previewRingtone() async {
    _previewing = true;
    notifyListeners();
    _previewTimer?.cancel();
    _previewTimer = Timer(_previewLength, () {
      _previewing = false;
      notifyListeners();
    });
    await _invoke('previewRingtone', {'ringtoneUri': _ringtoneUri});
  }

  Future<void> stopPreview() async {
    _previewTimer?.cancel();
    final was = _previewing;
    _previewing = false;
    if (was) notifyListeners();
    if (was) await _invoke('stopPreview');
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    super.dispose();
  }
}

/// Общий экземпляр приложения.
final CallAlertService callAlerts = CallAlertService();
