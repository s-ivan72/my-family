import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/family_models.dart';

class FamilyController extends ChangeNotifier {
  FamilyController({this.enableDeviceSensors = true});

  static const _kProfileKey = 'mf_profile_v1';
  static const _kZonesKey = 'mf_zones_v1';
  static const _kMessagesKey = 'mf_messages_v1';
  static const _kSettingsKey = 'mf_settings_v1';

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

  List<FamilyMember> get members {
    final now = DateTime.now();
    final userName = _profile?.userName ?? 'Я';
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

    final profileRaw = _prefs!.getString(_kProfileKey);
    if (profileRaw != null) {
      _profile = FamilyProfile.fromJson(
        jsonDecode(profileRaw) as Map<String, dynamic>,
      );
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

    final settingsRaw = _prefs!.getString(_kSettingsKey);
    if (settingsRaw != null) {
      _settings = AppSettings.fromJson(
        jsonDecode(settingsRaw) as Map<String, dynamic>,
      );
    }

    _initialized = true;
    notifyListeners();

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
            'Добро пожаловать в локальный прототип $appVersionLabel! Сообщения, зоны и события SOS сохраняются на этом устройстве.',
        timestamp: now.subtract(const Duration(minutes: 5)),
        kind: MessageKind.text,
      ),
    ];
  }

  Future<void> createFamily({
    required String familyName,
    required String userName,
    String? inviteCode,
  }) async {
    final cleanFamily = familyName.trim().isEmpty
        ? 'Наша семья'
        : familyName.trim();
    final cleanUser = userName.trim().isEmpty ? 'Иван' : userName.trim();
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
    _profile = FamilyProfile(
      familyName: 'Семья ($cleanCode)',
      inviteCode: cleanCode,
      userName: cleanUser,
    );
    await _saveProfile();
    notifyListeners();
  }

  Future<void> enterDemoFamily() async {
    await createFamily(
      familyName: 'Тестовая семья',
      userName: 'Иван',
      inviteCode: 'DEMO72',
    );
  }

  Future<void> leaveFamily() async {
    _profile = null;
    await _prefs?.remove(_kProfileKey);
    notifyListeners();
  }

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
      id: 'geo_${DateTime.now().microsecondsSinceEpoch}',
      senderName: 'Геозона «${zone.name}»',
      text:
          '$sender $action «${zone.name}» (радиус ${zone.radiusMeters} м) в $time. [Тестовое событие]',
      timestamp: DateTime.now(),
      kind: MessageKind.geofence,
    );
    _messages = [..._messages, msg];
    await _saveMessages();
    notifyListeners();
  }

  Future<void> sendChatMessage(
    String text, {
    MessageKind kind = MessageKind.text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final msg = ChatMessage(
      id: 'msg_${DateTime.now().microsecondsSinceEpoch}',
      senderName: _profile?.userName ?? 'Я',
      text: clean,
      timestamp: DateTime.now(),
      kind: kind,
    );
    _messages = [..._messages, msg];
    await _saveMessages();
    notifyListeners();
  }

  Future<void> triggerSos() async {
    final now = DateTime.now();
    final time = formatTimeHm(now);
    final coordsText = _hasRealLocation
        ? '${_currentLat.toStringAsFixed(5)}, ${_currentLng.toStringAsFixed(5)}'
        : 'координаты не определены (ориентир: ${_currentLat.toStringAsFixed(4)}, ${_currentLng.toStringAsFixed(4)})';
    final batteryText = _batteryLevel != null ? ', заряд $_batteryLevel%' : '';
    final msg = ChatMessage(
      id: 'sos_${now.microsecondsSinceEpoch}',
      senderName: _profile?.userName ?? 'Я',
      text:
          'СИГНАЛ SOS! Нужна помощь. Время: $time. Координаты: $coordsText$batteryText.',
      timestamp: now,
      kind: MessageKind.sos,
    );
    _messages = [..._messages, msg];
    await _saveMessages();
    notifyListeners();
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

  Future<void> _saveSettings() async {
    await _prefs?.setString(_kSettingsKey, jsonEncode(_settings.toJson()));
  }
}
