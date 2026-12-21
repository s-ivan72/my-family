import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/call_log.dart';
import 'call_alert_service.dart';
import 'cloud_service.dart';
import 'voice_service.dart';

enum CallPhase { idle, outgoing, incoming, connecting, active, ended }

enum PeerStatus { inviting, connecting, connected }

/// Снимок состояния одного собеседника в звонке (для UI).
class CallParticipant {
  const CallParticipant({
    required this.id,
    required this.name,
    required this.status,
    this.renderer,
    this.hasVideo = false,
  });

  final String id;
  final String name;
  final PeerStatus status;
  final RTCVideoRenderer? renderer;
  final bool hasVideo;

  String get statusLabel {
    switch (status) {
      case PeerStatus.inviting:
        return 'Вызываем…';
      case PeerStatus.connecting:
        return 'Подключается…';
      case PeerStatus.connected:
        return 'В разговоре';
    }
  }
}

class _PeerSession {
  _PeerSession({
    required this.peerId,
    required this.name,
    this.status = PeerStatus.inviting,
  });

  final String peerId;
  String name;
  PeerStatus status;
  RTCPeerConnection? pc;
  RTCVideoRenderer? renderer;
  bool rendererInitialized = false;
  MediaStream? remoteStream;
  bool hasVideo = false;
  bool remoteSet = false;
  final List<RTCIceCandidate> queuedCandidates = [];
  Timer? ringTimer;
  Timer? disconnectTimer;
}

/// Голосовые и видеозвонки через WebRTC (1-на-1 и групповой P2P mesh);
/// сигналы идут через таблицу call_signals в Supabase без изменения схемы БД.
class CallService extends ChangeNotifier {
  CallService({
    required this.cloud,
    required this.familyId,
    required this.nameOf,
    this.myName,
    this.myUserId,
    this.onLog,
    CallAlertService? alerts,
    this.micPermission,
    this.cameraPermission,
    this.userMediaOpener,
  }) : _alerts = alerts ?? callAlerts;

  /// Подмена проверок разрешений и открытия камеры/микрофона (для тестов).
  final Future<String?> Function()? micPermission;
  final Future<String?> Function()? cameraPermission;
  final Future<MediaStream> Function(Map<String, dynamic> constraints)?
  userMediaOpener;

  final CallAlertService _alerts;

  final CloudService cloud;
  final String? Function() familyId;
  final String Function(String userId) nameOf;
  final String Function()? myName;
  final String? Function()? myUserId;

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
  String? _primaryPeerId;
  String _primaryPeerName = '';
  String _endReason = '';
  bool _muted = false;
  bool _speaker = false;
  bool _isVideo = false;
  bool _videoEnabled = false;
  bool _frontCamera = true;

  /// false, если нет разрешения на камеру или камера недоступна: звонок идёт,
  /// мы слышим и видим собеседника, но своё видео не отправляем.
  bool _allowLocalVideo = true;
  bool get localCameraAvailable =>
      _localStream?.getVideoTracks().isNotEmpty ?? false;
  DateTime? _connectedAt;
  bool _incoming = false;
  DateTime _startedAt = DateTime.now();

  final Map<String, _PeerSession> _peers = {};
  final Map<String, List<RTCIceCandidate>> _orphanCandidates = {};
  List<Map<String, String>> _incomingPeers = [];
  String? _incomingOfferSdp;

  MediaStream? _localStream;
  RTCVideoRenderer? _localRenderer;
  bool _localRendererInitialized = false;

  CallPhase get phase => _phase;
  String get peerName {
    if (_peers.length > 1) {
      return _peers.values.map((p) => p.name).join(', ');
    }
    return _primaryPeerName;
  }

  String get endReason => _endReason;
  bool get muted => _muted;
  bool get speaker => _speaker;
  bool get isVideo => _isVideo;
  bool get videoEnabled => _videoEnabled;
  bool get frontCamera => _frontCamera;
  DateTime? get connectedAt => _connectedAt;
  bool get busy => _phase != CallPhase.idle && _phase != CallPhase.ended;
  RTCVideoRenderer? get localRenderer =>
      _localRendererInitialized ? _localRenderer : null;

  List<CallParticipant> get participants => [
    for (final p in _peers.values)
      CallParticipant(
        id: p.peerId,
        name: p.name,
        status: p.status,
        renderer: p.rendererInitialized ? p.renderer : null,
        hasVideo: p.hasVideo,
      ),
  ];

  Set<String> get participantIds => _peers.keys.toSet();

  bool isInCall(String userId) => _peers.containsKey(userId);

  Timer? _pollTimer;
  Timer? _incomingRingTimer;
  String? _pendingAction;
  DateTime? _pendingActionAt;
  Timer? _resetTimer;
  int _tickCount = 0;
  bool _polling = false;
  DateTime? _cursor;
  Duration? _serverOffset;
  final Set<String> _seen = {};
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

  @visibleForTesting
  void debugSetActiveCall({
    required String callId,
    required List<CallParticipant> participants,
    bool isVideo = false,
    CallPhase phase = CallPhase.active,
  }) {
    _callId = callId;
    _isVideo = isVideo;
    _videoEnabled = isVideo;
    _speaker = isVideo;
    _connectedAt = phase == CallPhase.active ? DateTime.now() : null;
    _peers.clear();
    for (final p in participants) {
      _peers[p.id] = _PeerSession(peerId: p.id, name: p.name, status: p.status)
        ..hasVideo = p.hasVideo;
    }
    if (participants.isNotEmpty) {
      _primaryPeerId = participants.first.id;
      _primaryPeerName = participants.first.name;
    }
    _phase = phase;
    notifyListeners();
  }

  void stop() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _cursor = null;
    _seen.clear();
    if (busy) unawaited(_finish('Звонок прерван', notifyPeer: true));
  }

  DateTime _serverNow() =>
      DateTime.now().toUtc().add(_serverOffset ?? Duration.zero);

  String _resolvePeerName(String userId, String? payloadName) {
    final known = nameOf(userId);
    if (known.isNotEmpty && known != 'Участник семьи') return known;
    if (payloadName != null && payloadName.trim().isNotEmpty) {
      return payloadName.trim();
    }
    return known.isEmpty ? 'Участник семьи' : known;
  }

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
    } finally {
      _polling = false;
    }
  }

  Future<void> _handle(CallSignal s) async {
    switch (s.type) {
      case 'offer':
        await _handleOffer(s);
      case 'answer':
        await _handleAnswer(s);
      case 'candidate':
        await _handleCandidate(s);
      case 'hangup':
        await _handlePeerExit(
          s,
          singleReason: _phase == CallPhase.incoming
              ? 'Пропущенный звонок'
              : 'Собеседник завершил звонок',
        );
      case 'decline':
        await _handlePeerExit(s, singleReason: 'Абонент отклонил звонок');
      case 'busy':
        await _handlePeerExit(s, singleReason: 'Абонент занят другим звонком');
    }
  }

  Future<void> _handleOffer(CallSignal s) async {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(s.payload) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final isVideoOffer = m['video'] == true;
    final joinExisting = m['join_existing'] == true;
    final callerName = m['caller_name'] as String?;

    // Новый участник подключается к уже идущему групповому звонку с тем же call_id:
    // принимаем автоматически без повторного рингтона.
    if (s.callId == _callId && busy) {
      if (_phase == CallPhase.incoming) return;
      if (_peers.containsKey(s.fromUser)) return;
      if (!joinExisting && _peers.isNotEmpty) {
        // Всё равно позволяем подключиться в тот же call_id.
      }
      final peerName = _resolvePeerName(s.fromUser, callerName);
      final session = _PeerSession(
        peerId: s.fromUser,
        name: peerName,
        status: PeerStatus.connecting,
      );
      _peers[s.fromUser] = session;
      notifyListeners();
      try {
        await _ensureLocalMedia(
          video: _isVideo,
          allowLocalVideo: _allowLocalVideo,
        );
        await _createPeerConnectionFor(session);
        await session.pc!.setRemoteDescription(
          RTCSessionDescription(m['sdp'] as String?, m['type'] as String?),
        );
        session.remoteSet = true;
        await _flushCandidates(session);
        final answer = await session.pc!.createAnswer({
          'offerToReceiveAudio': 1,
          'offerToReceiveVideo': _isVideo ? 1 : 0,
        });
        await session.pc!.setLocalDescription(answer);
        await _send(
          s.fromUser,
          _callId!,
          'answer',
          jsonEncode({'sdp': answer.sdp, 'type': answer.type}),
        );
      } catch (_) {
        await _removePeer(s.fromUser, notifyPeer: false);
      }
      return;
    }

    final fresh = _serverNow().difference(s.createdAt) < _maxOfferAge;
    if (!fresh) return;
    if (busy) {
      await _send(s.fromUser, s.callId, 'busy');
      return;
    }

    _resetTimer?.cancel();
    _incoming = true;
    _startedAt = DateTime.now();
    _callId = s.callId;
    _isVideo = isVideoOffer;
    _videoEnabled = isVideoOffer;
    _frontCamera = true;
    _speaker = isVideoOffer;
    _muted = false;
    _endReason = '';
    _incomingOfferSdp = s.payload;
    _peers.clear();
    _orphanCandidates.clear();

    final peerName = _resolvePeerName(s.fromUser, callerName);
    _primaryPeerId = s.fromUser;
    _primaryPeerName = peerName;
    _peers[s.fromUser] = _PeerSession(
      peerId: s.fromUser,
      name: peerName,
      status: PeerStatus.inviting,
    );

    final me = myUserId?.call();
    _incomingPeers = [];
    final rawPeers = m['peers'];
    if (rawPeers is List) {
      for (final item in rawPeers) {
        if (item is Map) {
          final id = item['id']?.toString();
          final nm = item['name']?.toString() ?? '';
          if (id != null && id.isNotEmpty && id != s.fromUser && id != me) {
            _incomingPeers.add({'id': id, 'name': nm});
          }
        }
      }
    }

    _setPhase(CallPhase.incoming);
    _incomingRingTimer?.cancel();
    _incomingRingTimer = Timer(_ringTimeout, () {
      if (_phase == CallPhase.incoming) {
        unawaited(_finish('Пропущенный звонок', notifyPeer: false));
      }
    });
    _applyPendingAction();
  }

  Future<void> _handleAnswer(CallSignal s) async {
    if (s.callId != _callId || !busy) return;
    final session = _peers[s.fromUser];
    if (session == null || session.pc == null) return;
    session.ringTimer?.cancel();
    try {
      final m = jsonDecode(s.payload) as Map<String, dynamic>;
      await session.pc!.setRemoteDescription(
        RTCSessionDescription(m['sdp'] as String?, m['type'] as String?),
      );
      session.remoteSet = true;
      session.status = PeerStatus.connecting;
      await _flushCandidates(session);
      if (_phase == CallPhase.outgoing) {
        _setPhase(CallPhase.connecting);
      } else {
        notifyListeners();
      }
    } catch (_) {
      if (_peers.length <= 1) {
        await _finish('Не удалось установить соединение', notifyPeer: true);
      } else {
        await _removePeer(s.fromUser, notifyPeer: true);
      }
    }
  }

  Future<void> _handleCandidate(CallSignal s) async {
    if (s.callId != _callId) return;
    try {
      final m = jsonDecode(s.payload) as Map<String, dynamic>;
      final c = RTCIceCandidate(
        m['candidate'] as String?,
        m['sdpMid'] as String?,
        m['sdpMLineIndex'] as int?,
      );
      final session = _peers[s.fromUser];
      if (session == null) {
        _orphanCandidates.putIfAbsent(s.fromUser, () => []).add(c);
        return;
      }
      if (session.pc != null && session.remoteSet) {
        await session.pc!.addCandidate(c);
      } else {
        session.queuedCandidates.add(c);
      }
    } catch (_) {}
  }

  Future<void> _handlePeerExit(
    CallSignal s, {
    required String singleReason,
  }) async {
    if (s.callId != _callId || !busy) return;
    if (_peers.length > 1 && _phase != CallPhase.incoming) {
      await _removePeer(s.fromUser, notifyPeer: false);
      return;
    }
    await _finish(singleReason, notifyPeer: false);
  }

  Future<void> _flushCandidates(_PeerSession session) async {
    final orphans = _orphanCandidates.remove(session.peerId);
    if (orphans != null) {
      session.queuedCandidates.addAll(orphans);
    }
    for (final c in List<RTCIceCandidate>.from(session.queuedCandidates)) {
      try {
        await session.pc?.addCandidate(c);
      } catch (_) {}
    }
    session.queuedCandidates.clear();
  }

  // ---------- действия пользователя ----------

  /// Начинает аудио- или видеозвонок 1-на-1. Возвращает текст ошибки, если звонок не начался.
  Future<String?> startCall(
    String userId,
    String name, {
    bool video = false,
  }) async {
    if (busy) return 'Вы уже разговариваете.';
    final fid = familyId();
    if (fid == null) return 'Звонки доступны только в семье на сервере.';
    final micErr = await (micPermission ?? ensureMicPermission)();
    if (micErr != null) return micErr;
    // Нет доступа к камере — НЕ сбрасываем звонок: говорим и видим собеседника без своего видео.
    _allowLocalVideo = true;
    if (video) {
      final camErr = await _checkCamera();
      if (camErr != null) _allowLocalVideo = false;
    }

    _resetTimer?.cancel();
    _incoming = false;
    _startedAt = DateTime.now();
    _callId = newUuid();
    _primaryPeerId = userId;
    _primaryPeerName = name;
    _isVideo = video;
    _videoEnabled = video;
    _frontCamera = true;
    _muted = false;
    _speaker = video;
    _endReason = '';
    _peers.clear();
    _orphanCandidates.clear();
    _incomingPeers = [];

    final session = _PeerSession(
      peerId: userId,
      name: name,
      status: PeerStatus.inviting,
    );
    _peers[userId] = session;
    _setPhase(CallPhase.outgoing);

    try {
      await _ensureLocalMedia(video: video, allowLocalVideo: _allowLocalVideo);
      await _createPeerConnectionFor(session);
      final offer = await session.pc!.createOffer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': video ? 1 : 0,
      });
      await session.pc!.setLocalDescription(offer);
      await cloud.sendSignal(
        familyId: fid,
        callId: _callId!,
        toUser: userId,
        type: 'offer',
        payload: jsonEncode({
          'sdp': offer.sdp,
          'type': offer.type,
          'video': video,
          'caller_name': myName?.call() ?? '',
          'peers': const <Map<String, String>>[],
        }),
      );
      session.ringTimer = Timer(_ringTimeout, () {
        if (session.status == PeerStatus.inviting && _peers.length <= 1) {
          unawaited(_finish('Нет ответа', notifyPeer: true));
        } else if (session.status == PeerStatus.inviting) {
          unawaited(_removePeer(userId, notifyPeer: true));
        }
      });
    } on CloudException catch (e) {
      await _finish(e.message, notifyPeer: false);
    } catch (_) {
      await _finish('Не удалось начать звонок', notifyPeer: false);
    }
    return null;
  }

  /// Добавляет нового участника семьи в уже идущий звонок (аудио или видео).
  Future<String?> addParticipant(String userId, String name) async {
    if (!busy || _phase == CallPhase.incoming || _callId == null) {
      return 'Добавить участника можно только во время активного звонка.';
    }
    final fid = familyId();
    if (fid == null) return 'Звонки доступны только в семье на сервере.';
    if (_peers.containsKey(userId)) {
      return 'Этот участник уже в звонке.';
    }

    final existingPeers = [
      for (final p in _peers.values) {'id': p.peerId, 'name': p.name},
    ];
    final session = _PeerSession(
      peerId: userId,
      name: name,
      status: PeerStatus.inviting,
    );
    _peers[userId] = session;
    notifyListeners();

    try {
      await _ensureLocalMedia(
        video: _isVideo,
        allowLocalVideo: _allowLocalVideo,
      );
      await _createPeerConnectionFor(session);
      final offer = await session.pc!.createOffer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': _isVideo ? 1 : 0,
      });
      await session.pc!.setLocalDescription(offer);
      await cloud.sendSignal(
        familyId: fid,
        callId: _callId!,
        toUser: userId,
        type: 'offer',
        payload: jsonEncode({
          'sdp': offer.sdp,
          'type': offer.type,
          'video': _isVideo,
          'caller_name': myName?.call() ?? '',
          'peers': existingPeers,
        }),
      );
      session.ringTimer = Timer(_ringTimeout, () {
        if (session.status == PeerStatus.inviting) {
          unawaited(_removePeer(userId, notifyPeer: true));
        }
      });
      return null;
    } on CloudException catch (e) {
      await _removePeer(userId, notifyPeer: false);
      return e.message;
    } catch (_) {
      await _removePeer(userId, notifyPeer: false);
      return 'Не удалось пригласить участника.';
    }
  }

  Future<String?> accept() async {
    if (_phase != CallPhase.incoming) return null;
    final micErr = await (micPermission ?? ensureMicPermission)();
    if (micErr != null) {
      await decline();
      return micErr;
    }
    _allowLocalVideo = true;
    if (_isVideo) {
      final camErr = await _checkCamera();
      if (camErr != null) _allowLocalVideo = false;
    }
    _incomingRingTimer?.cancel();
    // Рингтон и вибрация должны замолчать до старта аудио WebRTC.
    await _alerts.stopAll();
    _setPhase(CallPhase.connecting);

    final inviterId = _primaryPeerId;
    final inviter = inviterId == null ? null : _peers[inviterId];
    if (inviter == null || _incomingOfferSdp == null) {
      await _finish('Не удалось принять звонок', notifyPeer: true);
      return null;
    }

    try {
      await _ensureLocalMedia(
        video: _isVideo,
        allowLocalVideo: _allowLocalVideo,
      );
      await _createPeerConnectionFor(inviter);
      final m = jsonDecode(_incomingOfferSdp!) as Map<String, dynamic>;
      await inviter.pc!.setRemoteDescription(
        RTCSessionDescription(m['sdp'] as String?, m['type'] as String?),
      );
      inviter.remoteSet = true;
      inviter.status = PeerStatus.connecting;
      await _flushCandidates(inviter);
      final answer = await inviter.pc!.createAnswer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': _isVideo ? 1 : 0,
      });
      await inviter.pc!.setLocalDescription(answer);
      await cloud.sendSignal(
        familyId: familyId()!,
        callId: _callId!,
        toUser: inviterId!,
        type: 'answer',
        payload: jsonEncode({'sdp': answer.sdp, 'type': answer.type}),
      );

      // Подключаемся к остальным участникам, которые уже в этом звонке (P2P mesh).
      final extra = List<Map<String, String>>.from(_incomingPeers);
      _incomingPeers = [];
      for (final p in extra) {
        final pid = p['id']!;
        final pname = _resolvePeerName(pid, p['name']);
        if (!_peers.containsKey(pid)) {
          unawaited(_initiateMeshPeer(pid, pname));
        }
      }
    } on CloudException catch (e) {
      await _finish(e.message, notifyPeer: true);
    } catch (_) {
      await _finish('Не удалось принять звонок', notifyPeer: true);
    }
    return null;
  }

  Future<void> _initiateMeshPeer(String peerId, String name) async {
    final callId = _callId;
    final fid = familyId();
    if (callId == null || fid == null || !busy) return;
    final session = _PeerSession(
      peerId: peerId,
      name: name,
      status: PeerStatus.connecting,
    );
    _peers[peerId] = session;
    notifyListeners();
    try {
      await _createPeerConnectionFor(session);
      final offer = await session.pc!.createOffer({
        'offerToReceiveAudio': 1,
        'offerToReceiveVideo': _isVideo ? 1 : 0,
      });
      await session.pc!.setLocalDescription(offer);
      await _send(
        peerId,
        callId,
        'offer',
        jsonEncode({
          'sdp': offer.sdp,
          'type': offer.type,
          'video': _isVideo,
          'join_existing': true,
          'caller_name': myName?.call() ?? '',
        }),
      );
    } catch (_) {
      await _removePeer(peerId, notifyPeer: false);
    }
  }

  Future<void> decline() async {
    if (_phase != CallPhase.incoming) return;
    final peer = _primaryPeerId;
    final callId = _callId;
    if (peer != null && callId != null) {
      await _send(peer, callId, 'decline');
    }
    await _finish('', notifyPeer: false);
  }

  Future<void> hangUp() async {
    if (_phase == CallPhase.idle || _phase == CallPhase.ended) return;
    await _finish('Звонок завершён', notifyPeer: true);
  }

  void toggleMute() {
    _muted = !_muted;
    for (final t in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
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

  /// Включает или выключает локальную камеру во время видеозвонка.
  void toggleVideo() {
    final tracks = _localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    _videoEnabled = !_videoEnabled;
    for (final t in tracks) {
      t.enabled = _videoEnabled;
    }
    notifyListeners();
  }

  /// Переключает фронтальную / тыловую камеру.
  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
      _frontCamera = !_frontCamera;
      notifyListeners();
    } catch (_) {}
  }

  // ---------- WebRTC и ресурсы ----------

  Future<String?> _checkCamera() async {
    try {
      return await (cameraPermission ?? ensureCameraPermission)();
    } catch (_) {
      return 'Нет доступа к камере';
    }
  }

  Future<MediaStream> _openMedia(Map<String, dynamic> constraints) {
    final opener = userMediaOpener;
    if (opener != null) return opener(constraints);
    return navigator.mediaDevices.getUserMedia(constraints);
  }

  /// Открывает микрофон и (если можно) камеру. Три ступени, чтобы звонок не падал
  /// на эмуляторах и нестандартных камерах:
  /// 1) мягкие constraints {facingMode: user}; 2) просто video: true; 3) только звук.
  /// Видео собеседника при этом всё равно принимается (offerToReceiveVideo: 1).
  Future<void> _ensureLocalMedia({
    required bool video,
    bool allowLocalVideo = true,
  }) async {
    if (_localStream != null) return;
    const audio = {
      'echoCancellation': true,
      'noiseSuppression': true,
      'autoGainControl': true,
    };
    MediaStream? stream;
    if (video && allowLocalVideo) {
      for (final v in <Object>[
        {'facingMode': 'user'},
        true,
      ]) {
        try {
          final st = await _openMedia({'audio': audio, 'video': v});
          if (st.getVideoTracks().isNotEmpty) {
            stream = st;
            break;
          }
          for (final t in st.getTracks()) {
            await t.stop();
          }
        } catch (_) {}
      }
    }
    stream ??= await _openMedia({'audio': audio, 'video': false});
    _localStream = stream;
    for (final t in _localStream!.getAudioTracks()) {
      t.enabled = !_muted;
    }
    final hasCam = _localStream!.getVideoTracks().isNotEmpty;
    if (video) {
      _videoEnabled = hasCam;
      if (hasCam) {
        for (final t in _localStream!.getVideoTracks()) {
          t.enabled = true;
        }
        await _initLocalRenderer();
      }
    }
  }

  Future<void> _initLocalRenderer() async {
    if (_localStream == null) return;
    try {
      _localRenderer ??= RTCVideoRenderer();
      if (!_localRendererInitialized) {
        await _localRenderer!.initialize();
        _localRendererInitialized = true;
      }
      _localRenderer!.srcObject = _localStream;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _attachRemoteStream(
    _PeerSession session,
    MediaStream stream,
  ) async {
    session.remoteStream = stream;
    final hasVid = stream.getVideoTracks().isNotEmpty;
    if (hasVid) {
      session.hasVideo = true;
      try {
        session.renderer ??= RTCVideoRenderer();
        if (!session.rendererInitialized) {
          await session.renderer!.initialize();
          session.rendererInitialized = true;
        }
        session.renderer!.srcObject = stream;
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> _createPeerConnectionFor(_PeerSession session) async {
    final pc = await createPeerConnection(_iceServers);
    session.pc = pc;
    final local = _localStream;
    if (local != null) {
      for (final t in local.getTracks()) {
        await pc.addTrack(t, local);
      }
    }
    final callId = _callId;
    final peerId = session.peerId;

    pc.onIceCandidate = (c) {
      if (c.candidate == null || callId != _callId) return;
      unawaited(_send(peerId, callId!, 'candidate', jsonEncode(c.toMap())));
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (callId != _callId) return;
      if (event.streams.isNotEmpty) {
        unawaited(_attachRemoteStream(session, event.streams.first));
      } else if (event.track.kind == 'video') {
        session.hasVideo = true;
        notifyListeners();
      }
    };

    pc.onAddStream = (MediaStream stream) {
      if (callId != _callId) return;
      unawaited(_attachRemoteStream(session, stream));
    };

    pc.onIceConnectionState = (st) {
      if (callId != _callId) return;
      switch (st) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected:
        case RTCIceConnectionState.RTCIceConnectionStateCompleted:
          session.disconnectTimer?.cancel();
          session.ringTimer?.cancel();
          session.status = PeerStatus.connected;
          if (_phase != CallPhase.active && busy) {
            _connectedAt = DateTime.now();
            _setPhase(CallPhase.active);
            try {
              Helper.setSpeakerphoneOn(_speaker);
            } catch (_) {}
          } else {
            notifyListeners();
          }
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
          if (_peers.length > 1) {
            unawaited(_removePeer(peerId, notifyPeer: true));
          } else {
            unawaited(
              _finish(
                'Не удалось соединиться. Возможно, сеть (мобильный оператор или строгий NAT) блокирует прямое соединение.',
                notifyPeer: true,
              ),
            );
          }
        case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
          session.disconnectTimer?.cancel();
          session.disconnectTimer = Timer(const Duration(seconds: 10), () {
            if (callId != _callId || !busy) return;
            if (_peers.length > 1) {
              unawaited(_removePeer(peerId, notifyPeer: true));
            } else {
              unawaited(_finish('Связь потеряна', notifyPeer: true));
            }
          });
        default:
          break;
      }
    };
  }

  Future<void> _disposePeerSession(_PeerSession session) async {
    session.ringTimer?.cancel();
    session.disconnectTimer?.cancel();
    try {
      if (session.renderer != null) {
        session.renderer!.srcObject = null;
        if (session.rendererInitialized) {
          await session.renderer!.dispose();
        }
      }
    } catch (_) {}
    session.renderer = null;
    session.rendererInitialized = false;
    session.remoteStream = null;
    try {
      await session.pc?.close();
    } catch (_) {}
    session.pc = null;
  }

  Future<void> _removePeer(String peerId, {required bool notifyPeer}) async {
    final session = _peers.remove(peerId);
    if (session == null) return;
    final callId = _callId;
    if (notifyPeer && callId != null) {
      unawaited(_send(peerId, callId, 'hangup'));
    }
    await _disposePeerSession(session);
    if (_peers.isEmpty && busy) {
      await _finish('Все участники покинули звонок', notifyPeer: false);
    } else {
      notifyListeners();
    }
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
    final peerIds = List<String>.from(_peers.keys);
    final wasConnectedOrOutgoing = _phase != CallPhase.incoming;
    unawaited(_alerts.stopAll());
    _logCall(reason);
    _incomingRingTimer?.cancel();
    _endReason = reason;
    _setPhase(CallPhase.ended);

    if (notifyPeer && wasConnectedOrOutgoing && callId != null) {
      for (final pid in peerIds) {
        unawaited(_send(pid, callId, 'hangup'));
      }
    }

    final sessions = List<_PeerSession>.from(_peers.values);
    _peers.clear();
    _orphanCandidates.clear();
    _incomingPeers = [];
    for (final s in sessions) {
      await _disposePeerSession(s);
    }

    try {
      if (_localRenderer != null) {
        _localRenderer!.srcObject = null;
        if (_localRendererInitialized) {
          await _localRenderer!.dispose();
        }
      }
    } catch (_) {}
    _localRenderer = null;
    _localRendererInitialized = false;

    try {
      for (final t in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;
    _connectedAt = null;

    _resetTimer?.cancel();
    _resetTimer = Timer(Duration(seconds: reason.isEmpty ? 0 : 2), () {
      _callId = null;
      _primaryPeerId = null;
      _isVideo = false;
      _videoEnabled = false;
      _setPhase(CallPhase.idle);
    });
  }

  /// Записывает завершённый звонок в историю (на телефоне).
  void _logCall(String reason) {
    final callId = _callId;
    final peer = _primaryPeerId;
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
          peerName: peerName,
          incoming: _incoming,
          outcome: outcome,
          at: _startedAt,
          durationSec: duration,
          isVideo: _isVideo,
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
          unawaited(
            _alerts.startIncomingRing(_primaryPeerName, isVideo: _isVideo),
          );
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
    _incomingRingTimer?.cancel();
    _resetTimer?.cancel();
    for (final s in _peers.values) {
      s.ringTimer?.cancel();
      s.disconnectTimer?.cancel();
    }
    unawaited(_alerts.stopAll());
    super.dispose();
  }
}
