import 'dart:math';

const String appVersionLabel = 'v0.3.10';

String generateInviteCode([Random? random]) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final rng = random ?? Random();
  return List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join();
}

String formatTimeHm(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

class FamilyProfile {
  const FamilyProfile({
    required this.familyName,
    required this.inviteCode,
    required this.userName,
    this.familyId,
  });

  final String familyName;
  final String inviteCode;
  final String userName;

  /// Идентификатор семьи на сервере. null = локальная (демо) семья без синхронизации.
  final String? familyId;

  Map<String, dynamic> toJson() => {
    'familyName': familyName,
    'inviteCode': inviteCode,
    'userName': userName,
    'familyId': familyId,
  };

  factory FamilyProfile.fromJson(Map<String, dynamic> json) => FamilyProfile(
    familyName: (json['familyName'] as String?) ?? 'Наша семья',
    inviteCode: (json['inviteCode'] as String?) ?? 'FAM123',
    userName: (json['userName'] as String?) ?? 'Я',
    familyId: json['familyId'] as String?,
  );
}

class FamilyMember {
  const FamilyMember({
    required this.id,
    required this.name,
    required this.role,
    required this.latitude,
    required this.longitude,
    required this.batteryLevel,
    required this.updatedAt,
    required this.isDemo,
    required this.isCurrentUser,
    this.hasLocation = true,
  });

  /// false, если участник ещё не передавал координаты.
  final bool hasLocation;

  final String id;
  final String name;
  final String role;
  final double latitude;
  final double longitude;
  final int? batteryLevel;
  final DateTime updatedAt;
  final bool isDemo;
  final bool isCurrentUser;
}

class GeofenceZone {
  const GeofenceZone({
    required this.id,
    required this.name,
    required this.radiusMeters,
    required this.notificationsEnabled,
  });

  final String id;
  final String name;
  final int radiusMeters;
  final bool notificationsEnabled;

  GeofenceZone copyWith({
    String? name,
    int? radiusMeters,
    bool? notificationsEnabled,
  }) {
    return GeofenceZone(
      id: id,
      name: name ?? this.name,
      radiusMeters: radiusMeters ?? this.radiusMeters,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'radiusMeters': radiusMeters,
    'notificationsEnabled': notificationsEnabled,
  };

  factory GeofenceZone.fromJson(Map<String, dynamic> json) => GeofenceZone(
    id: (json['id'] as String?) ?? '',
    name: (json['name'] as String?) ?? 'Зона',
    radiusMeters: (json['radiusMeters'] as int?) ?? 200,
    notificationsEnabled: (json['notificationsEnabled'] as bool?) ?? true,
  );
}

enum MessageKind { text, status, sos, geofence, voice }

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderName,
    required this.text,
    required this.timestamp,
    required this.kind,
  });

  final String id;
  final String senderName;
  final String text;
  final DateTime timestamp;
  final MessageKind kind;

  Map<String, dynamic> toJson() => {
    'id': id,
    'senderName': senderName,
    'text': text,
    'timestamp': timestamp.toIso8601String(),
    'kind': kind.name,
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final kindName = (json['kind'] as String?) ?? 'text';
    final kind = MessageKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => MessageKind.text,
    );
    return ChatMessage(
      id: (json['id'] as String?) ?? '',
      senderName: (json['senderName'] as String?) ?? 'Семья',
      text: (json['text'] as String?) ?? '',
      timestamp:
          DateTime.tryParse((json['timestamp'] as String?) ?? '') ??
          DateTime.now(),
      kind: kind,
    );
  }
}

enum MapLayerType { scheme, satellite, hybrid, topo, cycle, streets }

extension MapLayerTypeInfo on MapLayerType {
  String get title => switch (this) {
    MapLayerType.scheme => 'Схема',
    MapLayerType.satellite => 'Спутник',
    MapLayerType.hybrid => 'Гибрид',
    MapLayerType.topo => 'Топо',
    MapLayerType.cycle => 'Вело',
    MapLayerType.streets => 'Улицы',
  };

  /// Подпись авторства (обязательна по условиям источников тайлов).
  String get attribution => switch (this) {
    MapLayerType.scheme => '© OpenStreetMap contributors',
    MapLayerType.satellite => '© Esri',
    MapLayerType.hybrid => '© Esri',
    MapLayerType.topo => '© OpenStreetMap, SRTM | © OpenTopoMap (CC-BY-SA)',
    MapLayerType.cycle => '© OpenStreetMap, © CyclOSM',
    MapLayerType.streets => '© Esri, HERE, Garmin, OpenStreetMap',
  };

  /// Максимальный «родной» масштаб тайлов слоя (выше тайлы растягиваются).
  int get maxNativeZoom => switch (this) {
    MapLayerType.topo => 17,
    MapLayerType.cycle => 18,
    _ => 19,
  };

  /// Поддомены для {s} в URL-шаблоне.
  List<String> get subdomains => switch (this) {
    MapLayerType.topo => const ['a', 'b', 'c'],
    MapLayerType.cycle => const ['a', 'b', 'c'],
    _ => const [],
  };

  /// URL-шаблоны слоёв снизу вверх.
  List<String> get tileUrls => switch (this) {
    MapLayerType.scheme => const [
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    ],
    MapLayerType.satellite => const [
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    ],
    MapLayerType.hybrid => const [
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
      'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Transportation/MapServer/tile/{z}/{y}/{x}',
      'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
    ],
    MapLayerType.topo => const [
      'https://{s}.tile.opentopomap.org/{z}/{x}/{y}.png',
    ],
    MapLayerType.cycle => const [
      'https://{s}.tile-cyclosm.openstreetmap.fr/cyclosm/{z}/{x}/{y}.png',
    ],
    MapLayerType.streets => const [
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
    ],
  };
}

class AppSettings {
  const AppSettings({
    this.batterySaverMode = false,
    this.seniorSimpleMode = false,
    this.mapLayer = MapLayerType.scheme,
    this.notificationsEnabled = true,
    this.keepAlive = true,
  });

  final bool batterySaverMode;
  final bool seniorSimpleMode;
  final MapLayerType mapLayer;
  final bool notificationsEnabled;
  final bool keepAlive;

  AppSettings copyWith({
    bool? batterySaverMode,
    bool? seniorSimpleMode,
    MapLayerType? mapLayer,
    bool? notificationsEnabled,
    bool? keepAlive,
  }) {
    return AppSettings(
      batterySaverMode: batterySaverMode ?? this.batterySaverMode,
      seniorSimpleMode: seniorSimpleMode ?? this.seniorSimpleMode,
      mapLayer: mapLayer ?? this.mapLayer,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      keepAlive: keepAlive ?? this.keepAlive,
    );
  }

  Map<String, dynamic> toJson() => {
    'batterySaverMode': batterySaverMode,
    'seniorSimpleMode': seniorSimpleMode,
    'mapLayer': mapLayer.name,
    'notificationsEnabled': notificationsEnabled,
    'keepAlive': keepAlive,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    batterySaverMode: (json['batterySaverMode'] as bool?) ?? false,
    seniorSimpleMode: (json['seniorSimpleMode'] as bool?) ?? false,
    mapLayer: MapLayerType.values.firstWhere(
      (l) => l.name == json['mapLayer'],
      orElse: () => MapLayerType.scheme,
    ),
    notificationsEnabled: (json['notificationsEnabled'] as bool?) ?? true,
    keepAlive: (json['keepAlive'] as bool?) ?? true,
  );
}
