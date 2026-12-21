const String appDownloadUrl =
    'https://github.com/s-ivan72/my-family/releases/latest';

/// Текст приглашения: ссылка на скачивание и код семьи.
String buildInviteText({required String code, String? familyName}) {
  final fam = (familyName ?? '').trim();
  final famPart = fam.isEmpty ? '' : ' «$fam»';
  return 'Присоединяйся к нашей семье$famPart в приложении «Моя семья» '
      '(карта, чат и звонки).\n'
      '1) Скачай приложение: $appDownloadUrl\n'
      '(файл my-family-arm64-v8a.apk, установи его)\n'
      '2) Открой приложение, выбери «Войти по коду» и введи код семьи: $code';
}
