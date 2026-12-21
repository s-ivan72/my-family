import 'dart:convert';

enum CallOutcome { answered, missed, declined, noAnswer, busy, failed }

/// Запись в истории вызовов. История хранится на телефоне (SharedPreferences):
/// сигналы звонков на сервере удаляются через 10 минут, отдельной таблицы истории нет.
class CallLogEntry {
  const CallLogEntry({
    required this.id,
    required this.peerId,
    required this.peerName,
    required this.incoming,
    required this.outcome,
    required this.at,
    this.durationSec = 0,
    this.isVideo = false,
  });

  final String id;
  final String peerId;
  final String peerName;
  final bool incoming;
  final CallOutcome outcome;
  final DateTime at;
  final int durationSec;
  final bool isVideo;

  bool get isMissed => incoming && outcome == CallOutcome.missed;

  Map<String, dynamic> toJson() => {
    'id': id,
    'peerId': peerId,
    'peerName': peerName,
    'incoming': incoming,
    'outcome': outcome.name,
    'at': at.toIso8601String(),
    'durationSec': durationSec,
    'isVideo': isVideo,
  };

  static CallLogEntry? tryParse(Object? raw) {
    try {
      final j = raw as Map<String, dynamic>;
      return CallLogEntry(
        id: j['id'] as String,
        peerId: j['peerId'] as String,
        peerName: (j['peerName'] as String?) ?? 'Участник семьи',
        incoming: j['incoming'] as bool? ?? false,
        outcome: CallOutcome.values.firstWhere(
          (o) => o.name == j['outcome'],
          orElse: () => CallOutcome.failed,
        ),
        at: DateTime.parse(j['at'] as String),
        durationSec: (j['durationSec'] as num?)?.toInt() ?? 0,
        isVideo: j['isVideo'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  static String encodeList(List<CallLogEntry> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<CallLogEntry> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final e in list)
          if (tryParse(e) != null) tryParse(e)!,
      ];
    } catch (_) {
      return [];
    }
  }

  String get directionLabel => incoming ? 'Входящий' : 'Исходящий';

  String get typeLabel => isVideo ? 'Видеозвонок' : 'Голосовой звонок';

  String get statusLabel {
    switch (outcome) {
      case CallOutcome.answered:
        return durationSec > 0
            ? 'Разговор ${formatCallDuration(durationSec)}'
            : 'Состоялся';
      case CallOutcome.missed:
        return 'Пропущенный';
      case CallOutcome.declined:
        return incoming ? 'Отклонён вами' : 'Абонент отклонил';
      case CallOutcome.noAnswer:
        return 'Нет ответа';
      case CallOutcome.busy:
        return 'Абонент занят';
      case CallOutcome.failed:
        return 'Не удалось соединиться';
    }
  }
}

String formatCallDuration(int sec) {
  final m = sec ~/ 60;
  final s = sec % 60;
  if (m == 0) return '$s с';
  if (s == 0) return '$m мин';
  return '$m мин $s с';
}

const _months = [
  'янв',
  'фев',
  'мар',
  'апр',
  'мая',
  'июн',
  'июл',
  'авг',
  'сен',
  'окт',
  'ноя',
  'дек',
];

String formatCallWhen(DateTime at, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final hm =
      '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(at.year, at.month, at.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'сегодня, $hm';
  if (diff == 1) return 'вчера, $hm';
  return '${at.day} ${_months[at.month - 1]}, $hm';
}
