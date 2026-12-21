import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/call_log.dart';
import 'call_alert_service.dart';
import 'cloud_service.dart';
import 'voice_service.dart';

enum CallPhase { idle, outgoing, incoming, connecting, active, ended }

/// Голосовые звонки 1 на 1 через WebRTC; сигналы идут через таблицу call_signals в Supabase.
/// Работают только пока приложение открыто. TURN-сервера нет: за строгим NAT/у некоторых
/// мобильных операторов соединение может не установиться.
class CallService extends ChangeNotifier {
  CallService({
    required this.cloud,
    required this.familyId,
    required this.nameOf,
    this.onLog,
    CallAlertService? alerts,
  }) : _alerts = alerts ?? callAlerts;

  final CallAlertService _alerts;

  final CloudService cloud;
  final String? Function() familyId;
  final String Function(String userId) nameOf;

  /// Вызывается, когда звонок завершился: запись для «Истории вызовов».
  final void Function(CallLogEntry entry)? onLog;

  static const _iceServers = {
    'iceServers': [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
          'stun:stun.cloudflare.com:3478',
        ],
      },
    ],
    'sdpSemantics': 'unified-plan',
  };
  static const _ringTimeout = Duration(seconds: 45);
  static const _maxOfferAge = Duration(seconds: 40);

  CallPhase _phase = CallPhase.idle;
  String? _callId;
  String? _peerId;
  String _peerName = '';
  String _endReason = '';
  bool _muted = false;
  bool _speaker = false;
  DateTime? _connectedAt;
  bool _incoming = false;
  DateTime _startedAt = DateTime.now();

  CallPhase get phase => _phase;
  String get peerName => _peerName;
  String get endReason => _endReason;
  bool get muted => _muted;
  bool get speaker => _speaker;
  DateTime? get connectedAt => _connectedAt;
  bool get busy => _phase != CallPhase.idle && _phase != CallPhase.ended;

  Timer? _pollTimer;
  Timer? _ringTimer;
  String? _pendingAction;
  DateTime? _pendingActionAt;
  Timer? _resetTimer;
  Timer? _disconnectTimer;
  int _tickCount = 0;
  bool _polling = false;
  DateTime? _cursor;
  Duration? _serverOffset;
  final Set<String> _seen = {};

  RTCPeerConnection? _pc;
  MediaStream? _local;
  String? _offerSdp;
  final List<RTCIceCandidate> _queued = [];
  bool _remoteSet = false;
  Future<void> _sendChain = Future.value();

  // ---------- опрос ----------

  void start() {
    _pollTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      _tickCount++;
      if (busy || _tickCount % 3 == 0) unawaited(_poll());
    });
  }

  /// «Принять» / «Сбросить» из уведомления на экране блокировки.
  /// Если приложение только запускается и звонок ещё не разобран, действие ждёт до 20 секунд.
  void handleExternalAction(String action) {
    if (action != 'accept' && action != 'decline') return;
    if (_phase == CallPhase.incoming) {
      if (action == 'accept') {
        unawaited(accept());
      } else {
        unawaited(decline());
      }
      return;
    }
    _pendingAction = action;
    _pendingActionAt = DateTime.now();
  }

  void _applyPendingAction() {
    final a = _pendingAction;
    final at = _pendingActionAt;
    _pendingAction = null;
    _pendingActionAt = null;
    if (a == null || at == null) return;
    if (DateTime.now().difference(at) > const Duration(seconds: 20)) return;
    handleExternalAction(a);
  }

  @visibleForTesting
  Future<void> debugHandleSignal(CallSignal s) => _handle(s);

  void stop() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _cursor = null;
    _seen.clear();
    if (busy) unawaited(_finish('Звонок прерван', notifyPeer: true));
  }

  DateTime _serverNow() =>
      DateTime.now().toUtc().add(_serverOffset ?? Duration.zero);

  Future<void> _poll() async {
    final fid = familyId();
    if (fid == null || _polling) return;
    _polling = true;
    try {
      if (_cursor == null || _serverOffset == null) {
        final t = await cloud.serverTime();
        _serverOffset = t.difference(DateTime.now().toUtc());
        _cursor = t.subtract(const Duration(seconds: 60));
      }
      final rows = await cloud.fetchSignals(fid, _cursor!);
      for (final s in rows) {
        if (s.createdAt.isAfter(_cursor!)) _cursor = s.createdAt;
        if (!_seen.add(s.id)) continue;
        await _handle(s);
      }
      if (_seen.length > 500) _seen.clear();
    } catch (_) {
      // Нет связи или не выполнен schema_calls.sql: тихо пробуем позже.
      // Понятная ошибка показывается, когда пользователь сам начинает звонок.
    } finally {
      _polling = false;
    }
  }

  Future<void> _handle(CallSignal s) async {
    switch (s.type) {
      case 'offer':
        final fresh = _serverNow().difference(s.createdAt) < _maxOfferAge;
        if (s.callId == _callId) return;
        if (!fresh) return;
        if (busy) {
          await _send(s.fromUser, s.callId, 'busy');
          return;
        }
        _resetTimer?.cancel();
        _incoming = true;
        _startedAt = DateTime.now();
        _callId = s.callId;
        _peerId = s.fromUser;
        _peerName = nameOf(s.fromUser);
        _offerSdp = s.payload;
        _queued.clear();
        _remoteSet = false;
        _muted = false;
        _speaker = false;
        _endReason = '';
        _setPhase(CallPhase.incoming);
        _ringTimer = Timer(_ringTimeout, () {
          if (_phase == CallPhase.incoming) {
            unawaited(_finish('Пропущенный звонок', notifyPeer: false));
          }
        });
        _applyPendingAction();
      case 'answer':
        if (s.callId != _callId || _phase != CallPhase.outgoing) return;
        _ringTimer?.cancel();
        try {
          final m = jsonDecode(s.payload) as Map<String, dynamic>;
          await _pc?.setRemoteDescription(
            RTCSessionDescription(m['sdp'] as String?, m['type'] as String?),
          );
          _remoteSet = true;
          await _flushCandidates();
          _setPhase(CallPhase.connecting);
        } catch (_) {
          await _finish('Не удалось установить соединение', notifyPeer: true);
        }
      case 'candidate':
        if (s.callId != _callId) return;
        try {
          final m = jsonDecode(s.payload) as Map<String, dynamic>;
          final c = RTCIceCandidate(
            m['candidate'] as String?,
            m['sdpMid'] as String?,
            m['sdpMLineIndex'] as int?,
          );
          if (_pc != null && _remoteSet) {
            await _pc!.addCandidate(c);
          } else {
            _queued.add(c);
          }
        } catch (_) {}
      case 'hangup':
        if (s.callId != _callId || !busy) return;
        await _finish(
          _phase == CallPhase.incoming
              ? 'Пропущенный звонок'
              : 'Собеседник завершил звонок',
          notifyPeer: false,
        );
      case 'decline':
        if (s.callId != _callId || !busy) return;
        await _finish('Абонент отклонил звонок', notifyPeer: false);
      case 'busy':
        if (s.callId != _callId || !busy) return;
        await _finish('Абонент занят другим звонком', notifyPeer: false);
    }
  }

  Future<void> _flushCandidates() async {
    for (final c in List<RTCIceCandidate>.from(_queued)) {
      try {
        await _pc?.addCandidate(c);
      } catch (_) {}
    }
    _queued.clear();
  }

  // ---------- действия пользователя ----------

  /// Возвращает текст ошибки, если звонок не начался.
  Future<String?> startCall(String userId, String name) async {
    if (busy) return 'Вы уже разговариваете.';
    final fid = familyId();
    if (fid == null) return 'Звонки доступны только в семье на сервере.';
    final err = await ensureMicPermission();
    if (err != null) return err;
    _resetTimer?.cancel();
    _incoming = false;
    _startedAt = DateTime.now();
    _callId = newUuid();
    _peerId = userId;
    _peerName = name;
    _muted = false;
    _speaker = false;
    _endReason = '';
    _remoteSet = false;
    _queued.clear();
    _setPhase(CallPhase.outgoing);
    try {
      await _createPc();
      final offer = await _pc!.createOffer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': 0,
      });
      await _pc!.setLocalDescription(offer);
      await cloud.sendSignal(
        familyId: fid,
        callId: _callId!,
        toUser: userId,
        type: 'offer',
        payload: jsonEncode({'sdp': offer.sdp, 'type': offer.type}),
      );
      _ringTimer = Timer(_ringTimeout, () {
        if (_phase == CallPhase.outgoing) {
          unawaited(_finish('Нет ответа', notifyPeer: true));
        }
      });
    } on CloudException catch (e) {
      await _finish(e.message, notifyPeer: false);
    } catch (_) {
      await _finish('Не удалось начать звонок', notifyPeer: false);
    }
    return null;
  }

  Future<String?> accept() async {
    if (_phase != CallPhase.incoming) return null;
    final err = await ensureMicPermission();
    if (err != null) {
      await decline();
      return err;
    }
    _ringTimer?.cancel();
    // Рингтон и вибрация должны замолчать до старта аудио WebRTC.
    await _alerts.stopAll();
    _setPhase(CallPhase.connecting);
    try {
      await _createPc();
      final m = jsonDecode(_offerSdp!) as Map<String, dynamic>;
      await _pc!.setRemoteDescription(
        RTCSessionDescription(m['sdp'] as String?, m['type'] as String?),
      );
      _remoteSet = true;
      await _flushCandidates();
      final answer = await _pc!.createAnswer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': 0,
      });
      await _pc!.setLocalDescription(answer);
      await cloud.sendSignal(
        familyId: familyId()!,
        callId: _callId!,
        toUser: _peerId!,
        type: 'answer',
        payload: jsonEncode({'sdp': answer.sdp, 'type': answer.type}),
      );
    } on CloudException catch (e) {
      await _finish(e.message, notifyPeer: true);
    } catch (_) {
      await _finish('Не удалось принять звонок', notifyPeer: true);
    }
    return null;
  }

  Future<void> decline() async {
    if (_phase != CallPhase.incoming) return;
    await _send(_peerId!, _callId!, 'decline');
    await _finish('', notifyPeer: false);
  }

  Future<void> hangUp() async {
    if (_phase == CallPhase.idle || _phase == CallPhase.ended) return;
    await _finish('Звонок завершён', notifyPeer: true);
  }

  void toggleMute() {
    _muted = !_muted;
    for (final t in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !_muted;
    }
    notifyListeners();
  }

  void toggleSpeaker() {
    _speaker = !_speaker;
    try {
      Helper.setSpeakerphoneOn(_speaker);
    } catch (_) {}
    notifyListeners();
  }

  // ---------- внутреннее ----------

  Future<void> _createPc() async {
    _local = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    final pc = await createPeerConnection(_iceServers);
    _pc = pc;
    for (final t in _local!.getAudioTracks()) {
      await pc.addTrack(t, _local!);
    }
    final callId = _callId;
    final peer = _peerId;
    pc.onIceCandidate = (c) {
      if (c.candidate == null || callId != _callId || peer == null) return;
      unawaited(_send(peer, callId!, 'candidate', jsonEncode(c.toMap())));
    };
    pc.onIceConnectionState = (st) {
      if (callId != _callId) return;
      switch (st) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected:
        case RTCIceConnectionState.RTCIceConnectionStateCompleted:
          _disconnectTimer?.cancel();
          if (_phase != CallPhase.active && busy) {
            _connectedAt = DateTime.now();
            _setPhase(CallPhase.active);
            try {
              Helper.setSpeakerphoneOn(_speaker);
            } catch (_) {}
          }
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
          unawaited(
            _finish(
              'Не удалось соединиться. Возможно, сеть (мобильный оператор или строгий NAT) блокирует прямое соединение.',
              notifyPeer: true,
            ),
          );
        case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
          _disconnectTimer?.cancel();
          _disconnectTimer = Timer(const Duration(seconds: 10), () {
            if (callId == _callId && busy) {
              unawaited(_finish('Связь потеряна', notifyPeer: true));
            }
          });
        default:
          break;
      }
    };
  }

  Future<void> _send(
    String to,
    String callId,
    String type, [
    String payload = '',
  ]) {
    final fid = familyId();
    if (fid == null) return Future.value();
    _sendChain = _sendChain.then((_) async {
      try {
        await cloud.sendSignal(
          familyId: fid,
          callId: callId,
          toUser: to,
          type: type,
          payload: payload,
        );
      } catch (_) {}
    });
    return _sendChain;
  }

  Future<void> _finish(String reason, {required bool notifyPeer}) async {
    if (_phase == CallPhase.idle || _phase == CallPhase.ended) return;
    final callId = _callId;
    final peer = _peerId;
    final wasConnectedOrOutgoing = _phase != CallPhase.incoming;
    unawaited(_alerts.stopAll());
    _logCall(reason);
    _ringTimer?.cancel();
    _disconnectTimer?.cancel();
    _endReason = reason;
    _setPhase(CallPhase.ended);
    if (notifyPeer &&
        wasConnectedOrOutgoing &&
        callId != null &&
        peer != null) {
      unawaited(_send(peer, callId, 'hangup'));
    }
    try {
      for (final t in _local?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await _local?.dispose();
    } catch (_) {}
    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;
    _local = null;
    _connectedAt = null;
    _resetTimer?.cancel();
    _resetTimer = Timer(Duration(seconds: reason.isEmpty ? 0 : 2), () {
      _callId = null;
      _peerId = null;
      _setPhase(CallPhase.idle);
    });
  }

  /// Записывает завершённый звонок в историю (на телефоне).
  void _logCall(String reason) {
    final callId = _callId;
    final peer = _peerId;
    if (callId == null || peer == null || onLog == null) return;
    final connected = _connectedAt;
    CallOutcome outcome;
    var duration = 0;
    if (connected != null) {
      outcome = CallOutcome.answered;
      duration = DateTime.now().difference(connected).inSeconds;
    } else if (_incoming) {
      if (_phase == CallPhase.incoming) {
        outcome = reason.isEmpty ? CallOutcome.declined : CallOutcome.missed;
      } else {
        outcome = CallOutcome.failed;
      }
    } else if (reason == 'Нет ответа') {
      outcome = CallOutcome.noAnswer;
    } else if (reason.startsWith('Абонент отклонил')) {
      outcome = CallOutcome.declined;
    } else if (reason.startsWith('Абонент занят')) {
      outcome = CallOutcome.busy;
    } else {
      outcome = CallOutcome.failed;
    }
    try {
      onLog!(
        CallLogEntry(
          id: callId,
          peerId: peer,
          peerName: _peerName,
          incoming: _incoming,
          outcome: outcome,
          at: _startedAt,
          durationSec: duration,
        ),
      );
    } catch (_) {}
  }

  void _setPhase(CallPhase p) {
    final prev = _phase;
    _phase = p;
    if (p != prev) {
      switch (p) {
        case CallPhase.incoming:
          unawaited(_alerts.startIncomingRing(_peerName));
        case CallPhase.outgoing:
          unawaited(_alerts.startOutgoingTone());
        case CallPhase.connecting:
        case CallPhase.active:
        case CallPhase.ended:
        case CallPhase.idle:
          if (prev == CallPhase.incoming || prev == CallPhase.outgoing) {
            unawaited(_alerts.stopAll());
          }
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _ringTimer?.cancel();
    _resetTimer?.cancel();
    _disconnectTimer?.cancel();
    unawaited(_alerts.stopAll());
    super.dispose();
  }
}
