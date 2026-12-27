import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/call_log.dart';
import '../models/family_models.dart';
import '../services/call_alert_service.dart';
import '../services/call_service.dart';
import '../services/cloud_service.dart';
import '../services/contacts_service.dart';
import '../services/notification_service.dart';
import '../services/subscription_service.dart';
import '../services/voice_service.dart';

class FamilyController extends ChangeNotifier {
  FamilyController({
    this.enableDeviceSensors = true,
    this.cloud,
    CallAlertService? alerts,
    SubscriptionService? subscriptions,
  }) : alerts = alerts ?? callAlerts,
       subscriptions = subscriptions ?? SubscriptionService.instance {
    this.subscriptions.addListener(notifyListeners);
    if (cloud != null) {
      calls = CallService(
        cloud: cloud!,
        familyId: () => isSynced ? _profile!.familyId : null,
        nameOf: (uid) {
          for (final m in _cloudMembers) {
            if (m.userId == uid) return m.name;
          }
          return 'Участник семьи';
        },
        myName: () => _profile?.userName ?? '',
        myUserId: () => cloud?.userId,
        onLog: _addCallLog,
        alerts: this.alerts,
      );
      this.alerts.onCallAction = calls!.handleExternalAction;
    }
  }

  final CloudService? cloud;

  /// Сервис проверки и оплаты семейной подписки через RuStore Pay.
  final SubscriptionService subscriptions;

  bool get hasActiveSubscription => subscriptions.isActive;

  /// Мелодия, вибрация и гудки звонков (настройка мелодии в «Настройках»).
  final CallAlertService alerts;

  // --- уведомления ---
  final Set<String> _notified = {};
  bool _notifyBaselineDone = false;
  bool chatTabVisible = false;
  int _chatOpenRequests = 0;
  int get chatOpenRequests => _chatOpenRequests;
  String notifyStatus = '';
  int unreadCount = 0;
  int incomingSeq = 0;
  String incomingBanner = '';

  void clearUnread() {
    if (unreadCount == 0) return;
    unreadCount = 0;
    notifyListeners();
  }

  CallPhase _lastCallPhase = CallPhase.idle;
  static const int _callNotifId = 2;

  /// Нажатие на уведомление: открыть чат.
  void requestOpenChat() {
    _chatOpenRequests++;
    notifyListeners();
  }

  Future<void> _initNotifications() async {
    if (cloud == null) return;
    final n = NotificationService.instance;
    n.onTap = (_) => requestOpenChat();
    await n.init();
    if (n.launchPayload != null) {
      n.launchPayload = null;
      requestOpenChat();
    }
    calls?.addListener(_onCallPhase);
  }

  void _onCallPhase() {
    final c = calls;
    if (c == null) return;
    final ph = c.phase;
    if (ph == _lastCallPhase) return;
    final n = NotificationService.instance;
    // Уведомление «Входящий звонок • Моя семья» с кнопками показывает CallAlertService.
    if (_lastCallPhase == CallPhase.incoming && ph != CallPhase.incoming) {
      unawaited(n.cancel(_callNotifId));
    }
    _lastCallPhase = ph;
  }

  /// Применяет настройки уведомлений и фоновой службы.
  Future<void> applyNotificationSettings({bool askPermission = false}) async {
    if (cloud == null || !isSynced) return;
    final n = NotificationService.instance;
    await n.init();
    if (_settings.notificationsEnabled || _settings.keepAlive) {
      if (askPermission) await n.requestPermission();
    }
    final enabled = await n.areEnabled();
    notifyStatus = enabled ? '' : 'Уведомления запрещены в настройках телефона (Приложения → Моя семья → Уведомления).';
    if (_settings.keepAlive) {
      await n.startKeepAlive();
      if (n.lastDiag.isNotEmpty) notifyStatus = n.lastDiag;
    } else {
      await n.stopKeepAlive();
    }
    notifyListeners();
  }

  Future<void> setNotificationsEnabled(bool v) async {
    _settings = _settings.copyWith(notificationsEnabled: v);
    await _saveSettings();
    notifyListeners();
    await applyNotificationSettings(askPermission: v);
  }

  Future<void> setKeepAlive(bool v) async {
    _settings = _settings.copyWith(keepAlive: v);
    await _saveSettings();
    notifyListeners();
    await applyNotificationSettings(askPermission: v);
  }

  /// Уведомления о новых сообщениях других участников (без дублей).
  void _notifyNew(List<CloudMessage> remote) {
    final myId = cloud?.userId;
    if (!_notifyBaselineDone) {
      // Первая загрузка после запуска: старые сообщения не озвучиваем.
      _notified.addAll(remote.map((e) => e.message.id));
      _notifyBaselineDone = true;
      return;
    }
    final n = NotificationService.instance;
    var anyNew = false;
    for (final e in remote) {
      final m = e.message;
      if (!_notified.add(m.id)) continue;
      if (e.userId == myId) continue;
      if (!_settings.notificationsEnabled) continue;
      if (n.appInForeground && chatTabVisible) continue;
      unreadCount++;
      final sos = m.kind == MessageKind.sos;
      final body = switch (m.kind) {
        MessageKind.voice => 'Голосовое сообщение',
        MessageKind.sos => m.text,
        _ => m.text,
      };
      final bannerBody = m.kind == MessageKind.voice
          ? 'Голосовое сообщение'
          : m.text;
      incomingBanner = 'Сообщение от ${m.senderName}: $bannerBody';
      incomingSeq++;
      anyNew = true;
      unawaited(
        n.show(
          id: m.id.hashCode & 0x3fffffff,
          title: sos ? 'SOS от ${m.senderName}' : m.senderName,
          body: body,
          payload: 'chat',
          urgent: sos,
        ),
      );
    }
    if (anyNew) notifyListeners();
  }

  /// Голосовые звонки (null без сервера).
  CallService? calls;
  final VoicePlayback voicePlayback = VoicePlayback();

  static const _kProfileKey = 'mf_profile_v1';
  static const _kZonesKey = 'mf_zones_v1';
  static const _kMessagesKey = 'mf_messages_v1';
  static const _kCallLogKey = 'mf_call_log_v1';
  static const _kSettingsKey = 'mf_settings_v1';
  static const _kPhotosKey = 'mf_contact_photos_v1';
  static const _kPendingKey = 'mf_pending_v1';
  static const _pollInterval = Duration(seconds: 4);
  static const _locationPushEvery = Duration(seconds: 30);

  // Красноярск по умолчанию, пока GPS не определил реальную позицию.
  static const double defaultLat = 56.0153;
  static const double defaultLng = 92.8932;

  SharedPreferences? _prefs;
  final bool enableDeviceSensors;

  bool _initialized = false;
  FamilyProfile? _profile;
  List<GeofenceZone> _zones = [];
  List<ChatMessage> _messages = [];
  AppSettings _settings = const AppSettings();

  double _currentLat = defaultLat;
  double _currentLng = defaultLng;
  bool _hasRealLocation = false;
  String _locationStatus = 'Координаты по умолчанию (нажмите «Обновить GPS»)';
  int? _batteryLevel;
  DateTime _lastUpdated = DateTime.now();
  bool _isRefreshingDevice = false;

  // --- синхронизация ---
  Timer? _pollTimer;
  bool _polling = false;
  String? _syncError;
  DateTime? _lastSyncAt;
  DateTime? _lastLocationPush;
  List<CloudMember> _cloudMembers = [];
  List<ChatMessage> _pending = [];

  // --- фото контактов (только на телефоне: contactKey -> путь к файлу) ---
  Map<String, String> _contactPhotos = {};

  /// Выбор фото из галереи; заменяется в тестах. Возвращает путь к файлу или null.
  Future<String?> Function(String contactKey) photoPicker =
      NativeBridge.pickAvatarPhoto;

  /// Путь к фото контакта, только если файл реально существует.
  String? contactPhotoPath(String key) {
    final p = _contactPhotos[key];
    if (p == null) return null;
    return File(p).existsSync() ? p : null;
  }

  Map<String, String> get contactPhotos => Map.unmodifiable(_contactPhotos);

  Future<void> setContactPhoto(String key, String path) async {
    final old = _contactPhotos[key];
    _contactPhotos = {..._contactPhotos, key: path};
    if (old != null && old != path) _deleteQuietly(old);
    await _saveContactPhotos();
    notifyListeners();
  }

  Future<void> removeContactPhoto(String key) async {
    final old = _contactPhotos[key];
    if (old == null) return;
    _contactPhotos = {..._contactPhotos}..remove(key);
    _deleteQuietly(old);
    await _saveContactPhotos();
    notifyListeners();
  }

  /// Открывает галерею и сохраняет фото. Возвращает текст ошибки или null.
  Future<String?> pickContactPhoto(String key) async {
    try {
      final path = await photoPicker(key);
      if (path == null) return null;
      await setContactPhoto(key, path);
      return null;
    } on PlatformException catch (e) {
      return e.message ?? 'Не удалось выбрать фото';
    } on MissingPluginException {
      return 'Выбор фото доступен только на Android';
    }
  }

  void _deleteQuietly(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  Future<void> _saveContactPhotos() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_kPhotosKey, jsonEncode(_contactPhotos));
  }

  List<CallLogEntry> _callLog = [];
  List<CallLogEntry> get callLog => List.unmodifiable(_callLog);

  void _addCallLog(CallLogEntry e) {
    _callLog = [e, ..._callLog.where((x) => x.id != e.id)];
    if (_callLog.length > 100) _callLog = _callLog.sublist(0, 100);
    unawaited(_saveCallLog());
    notifyListeners();
  }

  Future<void> _saveCallLog() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_kCallLogKey, CallLogEntry.encodeList(_callLog));
  }

  Future<void> clearCallLog() async {
    _callLog = [];
    await _saveCallLog();
    notifyListeners();
  }

  bool get initialized => _initialized;
  FamilyProfile? get profile => _profile;
  bool get isInFamily => _profile != null;
  List<GeofenceZone> get zones => List.unmodifiable(_zones);
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  AppSettings get settings => _settings;

  double get currentLat => _currentLat;
  double get currentLng => _currentLng;
  bool get hasRealLocation => _hasRealLocation;
  String get locationStatus => _locationStatus;
  int? get batteryLevel => _batteryLevel;
  DateTime get lastUpdated => _lastUpdated;
  bool get isRefreshingDevice => _isRefreshingDevice;

  /// Семья хранится на сервере и синхронизируется между телефонами.
  bool get isSynced => cloud != null && _profile?.familyId != null;
  String? get syncError => _syncError;
  DateTime? get lastSyncAt => _lastSyncAt;
  int get pendingCount => _pending.length;

  @override
  void dispose() {
    _pollTimer?.cancel();
    subscriptions.removeListener(notifyListeners);
    calls?.dispose();
    voicePlayback.dispose();
    super.dispose();
  }

  List<FamilyMember> get members {
    final now = DateTime.now();
    final userName = _profile?.userName ?? 'Я';
    if (isSynced) {
      final myId = cloud!.userId;
      return [
        FamilyMember(
          id: 'me',
          name: '$userName (вы)',
          role: _hasRealLocation ? 'GPS устройства' : 'По умолчанию',
          latitude: _currentLat,
          longitude: _currentLng,
          batteryLevel: _batteryLevel,
          updatedAt: _lastUpdated,
          isDemo: false,
          isCurrentUser: true,
        ),
        for (final m in _cloudMembers.where((m) => m.userId != myId))
          FamilyMember(
            id: m.userId,
            name: m.name,
            role: 'Участник семьи',
            latitude: m.lat ?? 0,
            longitude: m.lng ?? 0,
            batteryLevel: m.battery,
            updatedAt: m.updatedAt ?? now,
            isDemo: false,
            isCurrentUser: false,
            hasLocation: m.lat != null && m.lng != null,
          ),
      ];
    }
    return [
      FamilyMember(
        id: 'me',
        name: '$userName (вы)',
        role: _hasRealLocation ? 'GPS устройства' : 'По умолчанию',
        latitude: _currentLat,
        longitude: _currentLng,
        batteryLevel: _batteryLevel,
        updatedAt: _lastUpdated,
        isDemo: false,
        isCurrentUser: true,
      ),
      FamilyMember(
        id: 'demo_mom',
        name: 'Елена (демо)',
        role: 'Демо-участник',
        latitude: _currentLat + 0.0045,
        longitude: _currentLng + 0.0062,
        batteryLevel: 84,
        updatedAt: now.subtract(const Duration(minutes: 3)),
        isDemo: true,
        isCurrentUser: false,
      ),
      FamilyMember(
        id: 'demo_son',
        name: 'Артём (демо)',
        role: 'Демо-участник',
        latitude: _currentLat - 0.0038,
        longitude: _currentLng + 0.0041,
        batteryLevel: 42,
        updatedAt: now.subtract(const Duration(minutes: 7)),
        isDemo: true,
        isCurrentUser: false,
      ),
    ];
  }

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    await alerts.load();
    unawaited(alerts.init());

    final profileRaw = _prefs!.getString(_kProfileKey);
    if (profileRaw != null) {
      _profile = FamilyProfile.fromJson(
        jsonDecode(profileRaw) as Map<String, dynamic>,
      );
    }

    _callLog = CallLogEntry.decodeList(_prefs!.getString(_kCallLogKey));
    final photosRaw = _prefs!.getString(_kPhotosKey);
    if (photosRaw != null) {
      try {
        _contactPhotos = (jsonDecode(photosRaw) as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, v as String),
        );
      } catch (_) {
        _contactPhotos = {};
      }
    }

    final zonesRaw = _prefs!.getString(_kZonesKey);
    if (zonesRaw != null) {
      final list = jsonDecode(zonesRaw) as List<dynamic>;
      _zones = list
          .map((e) => GeofenceZone.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _zones = _defaultZones();
      await _saveZones();
    }

    final messagesRaw = _prefs!.getString(_kMessagesKey);
    if (messagesRaw != null) {
      final list = jsonDecode(messagesRaw) as List<dynamic>;
      _messages = list
          .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _messages = _defaultMessages();
      await _saveMessages();
    }

    final pendingRaw = _prefs!.getString(_kPendingKey);
    if (pendingRaw != null) {
      _pending = (jsonDecode(pendingRaw) as List<dynamic>)
          .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    final settingsRaw = _prefs!.getString(_kSettingsKey);
    if (settingsRaw != null) {
      _settings = AppSettings.fromJson(
        jsonDecode(settingsRaw) as Map<String, dynamic>,
      );
    }

    _initialized = true;
    await _initNotifications();
    notifyListeners();
    _startPolling();

    if (enableDeviceSensors) {
      await refreshDeviceStatus(requestLocationPermission: false);
    }
  }

  List<GeofenceZone> _defaultZones() => const [
    GeofenceZone(
      id: 'zone_home',
      name: 'Дом',
      radiusMeters: 200,
      notificationsEnabled: true,
    ),
    GeofenceZone(
      id: 'zone_school',
      name: 'Школа',
      radiusMeters: 150,
      notificationsEnabled: true,
    ),
    GeofenceZone(
      id: 'zone_work',
      name: 'Работа',
      radiusMeters: 250,
      notificationsEnabled: false,
    ),
  ];

  List<ChatMessage> _defaultMessages() {
    final now = DateTime.now();
    return [
      ChatMessage(
        id: 'welcome_1',
        senderName: 'Моя семья',
        text:
            'Добро пожаловать в «Мою семью» $appVersionLabel! Это локальная (демо) семья: сообщения хранятся только на этом устройстве. Создайте семью или войдите по коду, чтобы общаться с близкими.',
        timestamp: now.subtract(const Duration(minutes: 5)),
        kind: MessageKind.text,
      ),
    ];
  }

  Future<void> createFamily({
    required String familyName,
    required String userName,
    String? inviteCode,
    bool local = false,
  }) async {
    final cleanFamily = familyName.trim().isEmpty
        ? 'Наша семья'
        : familyName.trim();
    final cleanUser = userName.trim().isEmpty ? 'Иван' : userName.trim();
    if (!local && cloud != null) {
      final fam = await cloud!.createFamily(cleanFamily, cleanUser);
      await _enterFamily(
        FamilyProfile(
          familyName: fam.name,
          inviteCode: fam.inviteCode,
          userName: cleanUser,
          familyId: fam.id,
        ),
      );
      return;
    }
    final code = (inviteCode ?? generateInviteCode()).toUpperCase();
    _profile = FamilyProfile(
      familyName: cleanFamily,
      inviteCode: code,
      userName: cleanUser,
    );
    await _saveProfile();
    notifyListeners();
  }

  Future<void> joinByCode({
    required String code,
    required String userName,
  }) async {
    final cleanCode = code.trim().toUpperCase();
    final cleanUser = userName.trim().isEmpty ? 'Иван' : userName.trim();
    if (cloud != null) {
      final fam = await cloud!.joinFamily(cleanCode, cleanUser);
      await _enterFamily(
        FamilyProfile(
          familyName: fam.name,
          inviteCode: fam.inviteCode,
          userName: cleanUser,
          familyId: fam.id,
        ),
      );
      return;
    }
    _profile = FamilyProfile(
      familyName: 'Семья ($cleanCode)',
      inviteCode: cleanCode,
      userName: cleanUser,
    );
    await _saveProfile();
    notifyListeners();
  }

  Future<void> _enterFamily(FamilyProfile profile) async {
    _profile = profile;
    _callLog = [];
    unawaited(_saveCallLog());
    _messages = [];
    _pending = [];
    _cloudMembers = [];
    _syncError = null;
    _lastLocationPush = null;
    await _saveProfile();
    await _saveMessages();
    await _savePending();
    notifyListeners();
    _startPolling();
  }

  Future<void> enterDemoFamily() async {
    await createFamily(
      familyName: 'Демо-семья',
      userName: 'Иван',
      inviteCode: 'DEMO72',
      local: true,
    );
  }

  Future<void> leaveFamily() async {
    _pollTimer?.cancel();
    _notifyBaselineDone = false;
    _notified.clear();
    unawaited(NotificationService.instance.stopKeepAlive());
    _pollTimer = null;
    calls?.stop();
    final fid = _profile?.familyId;
    if (fid != null && cloud != null) {
      try {
        await cloud!.leaveFamily(fid);
      } catch (_) {
        // Нет связи: выходим локально, запись на сервере останется.
      }
    }
    _profile = null;
    _callLog = [];
    unawaited(_saveCallLog());
    _messages = _defaultMessages();
    _pending = [];
    _cloudMembers = [];
    _syncError = null;
    await _prefs?.remove(_kProfileKey);
    await _saveMessages();
    await _savePending();
    notifyListeners();
  }

  // ---------- синхронизация с сервером ----------

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!isSynced) {
      calls?.stop();
      return;
    }
    calls?.start();
    unawaited(applyNotificationSettings(askPermission: true));
    _pollTimer = Timer.periodic(_pollInterval, (_) => syncNow());
    unawaited(syncNow());
  }

  Future<void> syncNow() async {
    if (!isSynced || _polling) return;
    _polling = true;
    final fid = _profile!.familyId!;
    try {
      // 1) досылаем неотправленные сообщения
      for (final msg in List<ChatMessage>.from(_pending)) {
        if (msg.kind == MessageKind.voice) {
          final f = await VoiceStore.fileFor(msg.id);
          if (!await f.exists()) {
            _pending.removeWhere((p) => p.id == msg.id);
            await _savePending();
            continue;
          }
          try {
            await cloud!.sendVoiceMessage(
              id: msg.id,
              familyId: fid,
              senderName: msg.senderName,
              durationMs: int.tryParse(msg.text) ?? 0,
              base64Data: base64Encode(await f.readAsBytes()),
              createdAt: msg.timestamp,
            );
            _pending.removeWhere((p) => p.id == msg.id);
            await _savePending();
          } on CloudException catch (e) {
            _syncError = e.message;
            if (e.message == kCallsSchemaMissing) {
              // Сообщение останется в очереди, остальные не блокируем.
            }
          }
          continue;
        }
        await cloud!.sendMessage(
          id: msg.id,
          familyId: fid,
          senderName: msg.senderName,
          text: msg.text,
          kind: msg.kind,
          createdAt: msg.timestamp,
        );
        _pending.removeWhere((p) => p.id == msg.id);
        await _savePending();
      }
      // 2) свои координаты
      final now = DateTime.now();
      if (_hasRealLocation &&
          (_lastLocationPush == null ||
              now.difference(_lastLocationPush!) >= _locationPushEvery)) {
        await cloud!.pushLocation(
          familyId: fid,
          lat: _currentLat,
          lng: _currentLng,
          battery: _batteryLevel,
        );
        _lastLocationPush = now;
      }
      // 3) чат и участники
      final remote = await cloud!.fetchMessages(fid);
      _notifyNew(remote);
      final remoteIds = remote.map((e) => e.message.id).toSet();
      final merged = [
        ...remote.map((e) => e.message),
        ..._pending.where((p) => !remoteIds.contains(p.id)),
      ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      _messages = merged;
      _cloudMembers = await cloud!.fetchMembers(fid);
      if (!_pending.any((p) => p.kind == MessageKind.voice)) _syncError = null;
      _lastSyncAt = DateTime.now();
      await _saveMessages();
    } on CloudException catch (e) {
      _syncError = e.message;
    } catch (_) {
      _syncError = 'Нет связи с сервером. Сообщения сохранены и уйдут позже.';
    } finally {
      _polling = false;
    }
    notifyListeners();
  }

  /// Для серверной семьи сообщение уходит на сервер (при ошибке остаётся
  /// в очереди и уйдёт позже), для локальной сохраняется на устройстве.
  Future<void> _addMessage(ChatMessage msg) async {
    _messages = [..._messages, msg];
    if (isSynced) {
      _pending = [..._pending, msg];
      await _savePending();
    }
    await _saveMessages();
    notifyListeners();
    if (isSynced) {
      unawaited(syncNow());
    }
  }

  String _newMessageId(String prefix) => isSynced
      ? newUuid()
      : '${prefix}_${DateTime.now().microsecondsSinceEpoch}';

  Future<void> addZone({
    required String name,
    required int radiusMeters,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;
    final zone = GeofenceZone(
      id: 'zone_${DateTime.now().microsecondsSinceEpoch}',
      name: cleanName,
      radiusMeters: radiusMeters.clamp(50, 5000),
      notificationsEnabled: true,
    );
    _zones = [..._zones, zone];
    await _saveZones();
    notifyListeners();
  }

  Future<void> removeZone(String id) async {
    _zones = _zones.where((z) => z.id != id).toList();
    await _saveZones();
    notifyListeners();
  }

  Future<void> toggleZoneNotifications(String id, bool enabled) async {
    _zones = _zones
        .map((z) => z.id == id ? z.copyWith(notificationsEnabled: enabled) : z)
        .toList();
    await _saveZones();
    notifyListeners();
  }

  Future<void> triggerTestZoneEvent(
    GeofenceZone zone, {
    bool entered = true,
  }) async {
    final action = entered ? 'вошёл в зону' : 'покинул зону';
    final time = formatTimeHm(DateTime.now());
    final sender = _profile?.userName ?? 'Участник';
    final msg = ChatMessage(
      id: _newMessageId('geo'),
      senderName: 'Геозона «${zone.name}»',
      text:
          '$sender $action «${zone.name}» (радиус ${zone.radiusMeters} м) в $time. [Тестовое событие]',
      timestamp: DateTime.now(),
      kind: MessageKind.geofence,
    );
    await _addMessage(msg);
  }

  Future<void> sendChatMessage(
    String text, {
    MessageKind kind = MessageKind.text,
  }) async {
    var clean = text.trim();
    if (clean.isEmpty) return;
    if (clean.length > 2000) clean = clean.substring(0, 2000);
    final msg = ChatMessage(
      id: _newMessageId('msg'),
      senderName: _profile?.userName ?? 'Я',
      text: clean,
      timestamp: DateTime.now(),
      kind: kind,
    );
    await _addMessage(msg);
  }

  bool isPending(String id) => _pending.any((p) => p.id == id);

  /// Голосовое сообщение: только для семьи на сервере. Возвращает текст ошибки или null.
  Future<String?> sendVoiceMessage(String tempPath, int durationMs) async {
    if (!isSynced) {
      return 'Голосовые сообщения работают в семье на сервере (не в демо-семье).';
    }
    if (durationMs < 700) {
      return 'Слишком коротко. Говорите хотя бы секунду, потом нажмите «Отправить».';
    }
    final id = newUuid();
    try {
      final target = await VoiceStore.fileFor(id);
      await File(tempPath).copy(target.path);
      await File(tempPath).delete();
    } catch (_) {
      return 'Не удалось сохранить запись.';
    }
    final msg = ChatMessage(
      id: id,
      senderName: _profile?.userName ?? 'Я',
      text: durationMs.toString(),
      timestamp: DateTime.now(),
      kind: MessageKind.voice,
    );
    await _addMessage(msg);
    return null;
  }

  Future<String> fetchVoiceData(String id) => cloud!.fetchVoiceData(id);

  Future<void> triggerSos() async {
    final now = DateTime.now();
    final time = formatTimeHm(now);
    final coordsText = _hasRealLocation
        ? '${_currentLat.toStringAsFixed(5)}, ${_currentLng.toStringAsFixed(5)}'
        : 'координаты не определены (ориентир: ${_currentLat.toStringAsFixed(4)}, ${_currentLng.toStringAsFixed(4)})';
    final batteryText = _batteryLevel != null ? ', заряд $_batteryLevel%' : '';
    final msg = ChatMessage(
      id: _newMessageId('sos'),
      senderName: _profile?.userName ?? 'Я',
      text:
          'СИГНАЛ SOS! Нужна помощь. Время: $time. Координаты: $coordsText$batteryText.',
      timestamp: now,
      kind: MessageKind.sos,
    );
    await _addMessage(msg);
  }

  Future<void> setBatterySaverMode(bool enabled) async {
    _settings = _settings.copyWith(batterySaverMode: enabled);
    await _saveSettings();
    notifyListeners();
  }

  Future<void> setMapLayer(MapLayerType layer) async {
    _settings = _settings.copyWith(mapLayer: layer);
    await _saveSettings();
    notifyListeners();
  }

  Future<void> setSeniorSimpleMode(bool enabled) async {
    _settings = _settings.copyWith(seniorSimpleMode: enabled);
    await _saveSettings();
    notifyListeners();
  }

  Future<void> refreshDeviceStatus({
    bool requestLocationPermission = true,
  }) async {
    if (!enableDeviceSensors) return;
    _isRefreshingDevice = true;
    notifyListeners();

    try {
      final battery = Battery();
      _batteryLevel = await battery.batteryLevel;
    } catch (_) {
      // Игнорируем, если датчик батареи недоступен.
    }

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _locationStatus = 'Геолокация выключена в настройках телефона';
      } else {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied &&
            requestLocationPermission) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.always ||
            permission == LocationPermission.whileInUse) {
          final accuracy = _settings.batterySaverMode
              ? LocationAccuracy.low
              : LocationAccuracy.medium;
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: LocationSettings(
              accuracy: accuracy,
              timeLimit: const Duration(seconds: 8),
            ),
          );
          _currentLat = pos.latitude;
          _currentLng = pos.longitude;
          _hasRealLocation = true;
          _locationStatus = 'GPS обновлён в ${formatTimeHm(DateTime.now())}';
        } else if (permission == LocationPermission.deniedForever) {
          _locationStatus =
              'Доступ к геолокации запрещён навсегда — разрешите в настройках';
        } else {
          _locationStatus =
              'Нет доступа к GPS — нажмите «Обновить GPS» для запроса';
        }
      }
    } catch (_) {
      _locationStatus = 'Не удалось получить координаты GPS';
    }

    _lastUpdated = DateTime.now();
    _isRefreshingDevice = false;
    notifyListeners();
  }

  Future<void> _saveProfile() async {
    if (_profile == null) return;
    await _prefs?.setString(_kProfileKey, jsonEncode(_profile!.toJson()));
  }

  Future<void> _saveZones() async {
    await _prefs?.setString(
      _kZonesKey,
      jsonEncode(_zones.map((z) => z.toJson()).toList()),
    );
  }

  Future<void> _saveMessages() async {
    await _prefs?.setString(
      _kMessagesKey,
      jsonEncode(_messages.map((m) => m.toJson()).toList()),
    );
  }

  Future<void> _savePending() async {
    await _prefs?.setString(
      _kPendingKey,
      jsonEncode(_pending.map((m) => m.toJson()).toList()),
    );
  }

  Future<void> _saveSettings() async {
    await _prefs?.setString(_kSettingsKey, jsonEncode(_settings.toJson()));
  }
}
