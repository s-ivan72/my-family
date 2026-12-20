import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/family_models.dart';

const String kSupabaseUrl = 'https://fpscwdqevfeqpctzzlfb.supabase.co';
// Публичный (publishable/anon) ключ: по задумке Supabase он встраивается в приложение.
const String kSupabaseAnonKey =
    'sb_publishable_hlAQoxDFcDBVB2QFaGrUAg_LOPc_OWr';

const String kCallsSchemaMissing =
    'На сервере не выполнен schema_calls.sql: звонки и голосовые сообщения пока недоступны. Выполните этот файл в Supabase (SQL Editor → New query → Run).';

class CallSignal {
  const CallSignal({
    required this.id,
    required this.familyId,
    required this.callId,
    required this.fromUser,
    required this.toUser,
    required this.type,
    required this.payload,
    required this.createdAt,
  });
  final String id;
  final String familyId;
  final String callId;
  final String fromUser;
  final String toUser;
  final String type;
  final String payload;
  final DateTime createdAt;
}

/// Ошибка с готовым русским текстом для пользователя.
class CloudException implements Exception {
  CloudException(this.message);
  final String message;
  @override
  String toString() => message;
}

class CloudFamily {
  const CloudFamily({
    required this.id,
    required this.name,
    required this.inviteCode,
  });
  final String id;
  final String name;
  final String inviteCode;
}

class CloudMember {
  const CloudMember({
    required this.userId,
    required this.name,
    this.lat,
    this.lng,
    this.battery,
    this.updatedAt,
  });
  final String userId;
  final String name;
  final double? lat;
  final double? lng;
  final int? battery;
  final DateTime? updatedAt;
}

class CloudMessage {
  const CloudMessage(this.message, this.userId);
  final ChatMessage message;
  final String userId;
}

String newUuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-'
      '${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
}

/// Обёртка над Supabase. Все сетевые ошибки превращаются в [CloudException].
class CloudService {
  CloudService._(this._client);

  final SupabaseClient _client;

  /// Возвращает null, если инициализация не удалась (приложение работает локально).
  static Future<CloudService?> tryCreate() async {
    try {
      await Supabase.initialize(
        url: kSupabaseUrl,
        publishableKey: kSupabaseAnonKey,
      );
      return CloudService._(Supabase.instance.client);
    } catch (_) {
      return null;
    }
  }

  String? get userId => _client.auth.currentUser?.id;

  Future<T> _guard<T>(
    Future<T> Function() body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    try {
      return await body().timeout(timeout);
    } on CloudException {
      rethrow;
    } on AuthException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('anonymous')) {
        throw CloudException(
          'На сервере выключен анонимный вход. Включите «Allow anonymous sign-ins» в Supabase (Authentication → Sign In / Providers).',
        );
      }
      throw CloudException('Не удалось войти на сервер: ${e.message}');
    } on PostgrestException catch (e) {
      final m = '${e.message} ${e.details}'.toLowerCase();
      if (m.contains('family_not_found')) {
        throw CloudException('Семья с таким кодом не найдена. Проверьте код.');
      }
      if (m.contains('name_required')) {
        throw CloudException('Введите ваше имя.');
      }
      if (m.contains('call_signals') ||
          m.contains('voice_clips') ||
          m.contains('server_time') ||
          m.contains('messages_kind_check')) {
        throw CloudException(kCallsSchemaMissing);
      }
      if (e.code == 'PGRST202' ||
          e.code == '42P01' ||
          e.code == 'PGRST205' ||
          m.contains('could not find the function') ||
          m.contains('schema cache')) {
        throw CloudException(
          'На сервере ещё не создана база (не выполнен schema.sql). Обратитесь к тому, кто настраивает сервер.',
        );
      }
      throw CloudException('Ошибка сервера: ${e.message}');
    } catch (e) {
      if (e is Exception && e.toString().contains('TimeoutException')) {
        throw CloudException(
          'Сервер не отвечает. Проверьте интернет и попробуйте позже.',
        );
      }
      throw CloudException(
        'Нет связи с сервером. Проверьте интернет и попробуйте позже.',
      );
    }
  }

  Future<void> ensureSignedIn() => _guard(() async {
    if (_client.auth.currentSession == null) {
      await _client.auth.signInAnonymously();
    }
  });

  CloudFamily _family(dynamic j) {
    final m = Map<String, dynamic>.from(j as Map);
    return CloudFamily(
      id: m['family_id'] as String,
      name: m['name'] as String,
      inviteCode: m['invite_code'] as String,
    );
  }

  Future<CloudFamily> createFamily(String familyName, String userName) =>
      _guard(() async {
        await ensureSignedIn();
        final res = await _client.rpc(
          'create_family',
          params: {'p_family_name': familyName, 'p_user_name': userName},
        );
        return _family(res);
      });

  Future<CloudFamily> joinFamily(String code, String userName) =>
      _guard(() async {
        await ensureSignedIn();
        final res = await _client.rpc(
          'join_family',
          params: {'p_code': code, 'p_user_name': userName},
        );
        return _family(res);
      });

  Future<void> leaveFamily(String familyId) => _guard(() async {
    await _client.rpc('leave_family', params: {'p_family_id': familyId});
  });

  Future<void> sendMessage({
    required String id,
    required String familyId,
    required String senderName,
    required String text,
    required MessageKind kind,
    required DateTime createdAt,
  }) => _guard(() async {
    await ensureSignedIn();
    await _client
        .from('messages')
        .upsert(
          {
            'id': id,
            'family_id': familyId,
            'sender_name': senderName,
            'body': text,
            'kind': kind.name,
            'created_at': createdAt.toUtc().toIso8601String(),
          },
          onConflict: 'id',
          ignoreDuplicates: true,
        );
  });

  Future<List<CloudMessage>> fetchMessages(String familyId) => _guard(() async {
    await ensureSignedIn();
    final rows = await _client
        .from('messages')
        .select()
        .eq('family_id', familyId)
        .order('created_at', ascending: false)
        .limit(200);
    final list = (rows as List).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final kindName = (m['kind'] as String?) ?? 'text';
      return CloudMessage(
        ChatMessage(
          id: m['id'] as String,
          senderName: (m['sender_name'] as String?) ?? 'Семья',
          text: (m['body'] as String?) ?? '',
          timestamp: DateTime.parse(m['created_at'] as String).toLocal(),
          kind: MessageKind.values.firstWhere(
            (k) => k.name == kindName,
            orElse: () => MessageKind.text,
          ),
        ),
        m['user_id'] as String,
      );
    }).toList();
    return list.reversed.toList();
  });

  Future<List<CloudMember>> fetchMembers(String familyId) => _guard(() async {
    await ensureSignedIn();
    final members = await _client
        .from('family_members')
        .select()
        .eq('family_id', familyId);
    final locs = await _client
        .from('locations')
        .select()
        .eq('family_id', familyId);
    final locByUser = <String, Map<String, dynamic>>{
      for (final l in locs as List)
        (l as Map)['user_id'] as String: Map<String, dynamic>.from(l),
    };
    return (members as List).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final uid = m['user_id'] as String;
      final l = locByUser[uid];
      return CloudMember(
        userId: uid,
        name: (m['display_name'] as String?) ?? 'Участник',
        lat: (l?['lat'] as num?)?.toDouble(),
        lng: (l?['lng'] as num?)?.toDouble(),
        battery: (l?['battery'] as num?)?.toInt(),
        updatedAt: l == null
            ? null
            : DateTime.parse(l['updated_at'] as String).toLocal(),
      );
    }).toList();
  });

  Future<void> pushLocation({
    required String familyId,
    required double lat,
    required double lng,
    int? battery,
  }) => _guard(() async {
    await ensureSignedIn();
    await _client.from('locations').upsert({
      'family_id': familyId,
      'user_id': userId,
      'lat': lat,
      'lng': lng,
      'battery': battery,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'family_id,user_id');
  });

  // ---------- звонки и голосовые сообщения (schema_calls.sql) ----------

  Future<DateTime> serverTime() => _guard(() async {
    await ensureSignedIn();
    final res = await _client.rpc('server_time');
    return DateTime.parse(res as String);
  });

  Future<void> sendSignal({
    required String familyId,
    required String callId,
    required String toUser,
    required String type,
    String payload = '',
  }) => _guard(() async {
    await ensureSignedIn();
    await _client.from('call_signals').insert({
      'family_id': familyId,
      'call_id': callId,
      'to_user': toUser,
      'type': type,
      'payload': payload,
    });
  });

  /// Сигналы, адресованные мне, начиная с [since] (по времени сервера).
  Future<List<CallSignal>> fetchSignals(String familyId, DateTime since) =>
      _guard(() async {
        await ensureSignedIn();
        final rows = await _client
            .from('call_signals')
            .select()
            .eq('family_id', familyId)
            .eq('to_user', userId!)
            .gte('created_at', since.toUtc().toIso8601String())
            .order('created_at', ascending: true)
            .limit(200);
        return (rows as List).map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          return CallSignal(
            id: m['id'] as String,
            familyId: m['family_id'] as String,
            callId: m['call_id'] as String,
            fromUser: m['from_user'] as String,
            toUser: m['to_user'] as String,
            type: m['type'] as String,
            payload: (m['payload'] as String?) ?? '',
            createdAt: DateTime.parse(m['created_at'] as String),
          );
        }).toList();
      });

  Future<void> sendVoiceMessage({
    required String id,
    required String familyId,
    required String senderName,
    required int durationMs,
    required String base64Data,
    required DateTime createdAt,
  }) => _guard(() async {
    await ensureSignedIn();
    await _client
        .from('voice_clips')
        .upsert(
          {
            'id': id,
            'family_id': familyId,
            'duration_ms': durationMs,
            'data': base64Data,
          },
          onConflict: 'id',
          ignoreDuplicates: true,
        );
    await sendMessage(
      id: id,
      familyId: familyId,
      senderName: senderName,
      text: durationMs.toString(),
      kind: MessageKind.voice,
      createdAt: createdAt,
    );
  }, timeout: const Duration(minutes: 3));

  Future<String> fetchVoiceData(String id) => _guard(() async {
    await ensureSignedIn();
    final row = await _client
        .from('voice_clips')
        .select('data')
        .eq('id', id)
        .maybeSingle();
    if (row == null) {
      throw CloudException('Голосовое сообщение не найдено на сервере.');
    }
    return row['data'] as String;
  }, timeout: const Duration(minutes: 3));
}
