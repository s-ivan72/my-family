import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import 'cloud_service.dart';

const int kMaxVoiceSeconds = 90;

/// Локальное хранилище файлов голосовых сообщений.
class VoiceStore {
  static Future<File> fileFor(String id) async {
    final dir = await getApplicationSupportDirectory();
    final d = Directory('${dir.path}/voice');
    if (!await d.exists()) await d.create(recursive: true);
    return File('${d.path}/$id.m4a');
  }
}

/// Запрос разрешения на микрофон. Возвращает текст ошибки или null, если всё хорошо.
Future<String?> ensureMicPermission() async {
  var st = await Permission.microphone.status;
  if (st.isGranted) return null;
  st = await Permission.microphone.request();
  if (st.isGranted) return null;
  if (st.isPermanentlyDenied) {
    return 'Доступ к микрофону запрещён. Разрешите его в настройках телефона: Приложения → Моя семья → Разрешения → Микрофон.';
  }
  return 'Нужен доступ к микрофону. Нажмите на микрофон ещё раз и выберите «Разрешить».';
}

class VoiceRecorder extends ChangeNotifier {
  final AudioRecorder _rec = AudioRecorder();
  Timer? _tick;
  DateTime? _startedAt;
  bool _recording = false;
  Duration _elapsed = Duration.zero;

  bool get recording => _recording;
  Duration get elapsed => _elapsed;

  /// Автоостановка по лимиту длины: вызывается с готовым результатом.
  void Function(String path, int durationMs)? onLimit;

  /// Возвращает текст ошибки или null.
  Future<String?> start() async {
    if (_recording) return null;
    final err = await ensureMicPermission();
    if (err != null) return err;
    try {
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/rec_${DateTime.now().microsecondsSinceEpoch}.m4a';
      await _rec.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 24000,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: path,
      );
      _recording = true;
      _startedAt = DateTime.now();
      _elapsed = Duration.zero;
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        _elapsed = DateTime.now().difference(_startedAt!);
        notifyListeners();
        if (_elapsed.inSeconds >= kMaxVoiceSeconds) {
          unawaited(_autoStop());
        }
      });
      notifyListeners();
      return null;
    } catch (e) {
      _recording = false;
      _tick?.cancel();
      notifyListeners();
      return 'Не удалось начать запись звука: $e';
    }
  }

  Future<void> _autoStop() async {
    final r = await stop();
    if (r != null) onLimit?.call(r.path, r.durationMs);
  }

  /// Останавливает запись. null, если запись не шла или файл пуст.
  Future<({String path, int durationMs})?> stop() async {
    if (!_recording) return null;
    _tick?.cancel();
    final ms = DateTime.now().difference(_startedAt!).inMilliseconds;
    _recording = false;
    notifyListeners();
    try {
      final path = await _rec.stop();
      if (path == null) return null;
      final f = File(path);
      if (!await f.exists() || await f.length() < 200) return null;
      return (path: path, durationMs: ms);
    } catch (_) {
      return null;
    }
  }

  Future<void> cancel() async {
    final r = await stop();
    if (r != null) {
      try {
        await File(r.path).delete();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _rec.dispose();
    super.dispose();
  }
}

/// Воспроизведение голосовых сообщений: одно за раз.
class VoicePlayback extends ChangeNotifier {
  AudioPlayer? _p;

  AudioPlayer get _player {
    final existing = _p;
    if (existing != null) return existing;
    final p = AudioPlayer();
    p.onPositionChanged.listen((pos) {
      _position = pos;
      notifyListeners();
    });
    p.onPlayerComplete.listen((_) {
      _playingId = null;
      _position = Duration.zero;
      notifyListeners();
    });
    return _p = p;
  }

  String? _playingId;
  String? _loadingId;
  Duration _position = Duration.zero;
  String? error;

  String? get playingId => _playingId;
  String? get loadingId => _loadingId;
  Duration get position => _position;

  /// [fetchBase64] нужен, если файла нет на телефоне.
  Future<void> toggle(String id, Future<String> Function() fetchBase64) async {
    error = null;
    if (_playingId == id) {
      await _player.stop();
      _playingId = null;
      _position = Duration.zero;
      notifyListeners();
      return;
    }
    try {
      await _player.stop();
      _playingId = null;
      _loadingId = id;
      notifyListeners();
      final f = await VoiceStore.fileFor(id);
      if (!await f.exists() || await f.length() == 0) {
        final data = await fetchBase64();
        await f.writeAsBytes(base64Decode(data), flush: true);
      }
      await _player.play(DeviceFileSource(f.path));
      _playingId = id;
      _position = Duration.zero;
    } on CloudException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Не удалось воспроизвести голосовое сообщение.';
    } finally {
      _loadingId = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _p?.dispose();
    super.dispose();
  }
}
