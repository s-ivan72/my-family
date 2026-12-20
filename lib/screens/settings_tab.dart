import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/family_models.dart';
import '../state/family_controller.dart';

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key, required this.controller});

  final FamilyController controller;

  Future<void> _copyInviteCode(BuildContext context, String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Код семьи $code скопирован')));
  }

  @override
  Widget build(BuildContext context) {
    final profile = controller.profile;
    final settings = controller.settings;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (profile != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.familyName,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Участник: ${profile.userName}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    !controller.isSynced
                        ? 'Режим: локальная семья (без синхронизации)'
                        : controller.syncError != null
                        ? 'Сервер: ошибка. ' + controller.syncError!
                        : controller.lastSyncAt == null
                        ? 'Сервер: подключаемся...'
                        : 'Сервер: синхронизировано в ' +
                              formatTimeHm(controller.lastSyncAt!),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: controller.syncError != null
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Код приглашения в семью',
                                style: theme.textTheme.labelMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                profile.inviteCode,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  letterSpacing: 3,
                                  fontWeight: FontWeight.bold,
                                  color: colors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              _copyInviteCode(context, profile.inviteCode),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('Скопировать'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.battery_saver_rounded),
                title: const Text('Экономный режим батареи'),
                subtitle: const Text(
                  'Снижает точность и частоту опроса GPS для экономии заряда',
                ),
                value: settings.batterySaverMode,
                onChanged: controller.setBatterySaverMode,
              ),
              if (controller.isSynced) ...[
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('notif_switch'),
                  title: const Text('Уведомления о сообщениях и звонках'),
                  subtitle: const Text(
                    'Всплывающее уведомление с именем и текстом, пока приложение работает',
                  ),
                  value: settings.notificationsEnabled,
                  onChanged: controller.setNotificationsEnabled,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('keepalive_switch'),
                  title: const Text('Работать в фоне («Семья на связи»)'),
                  subtitle: Text(
                    controller.notifyStatus.isNotEmpty
                        ? controller.notifyStatus
                        : 'Постоянное тихое уведомление, чтобы телефон не усыплял приложение. Если приложение закрыть смахиванием или его выгрузит система, уведомлений не будет.',
                  ),
                  value: settings.keepAlive,
                  onChanged: controller.setKeepAlive,
                ),
              ],
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.text_increase_rounded),
                title: const Text('Простой режим (крупный шрифт)'),
                subtitle: const Text(
                  'Увеличивает размер шрифта для старших родственников',
                ),
                value: settings.seniorSimpleMode,
                onChanged: controller.setSeniorSimpleMode,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Card(
          color: colors.secondaryContainer.withValues(alpha: 0.45),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: colors.primary),
                    const SizedBox(width: 8),
                    Text(
                      'О версии $appVersionLabel',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Это первоначальный локальный прототип (MVP) без облачной синхронизации между разными телефонами. '
                  'Сообщения чата, геозоны и настройки сохраняются локально на этом устройстве. '
                  'Участники на карте с пометкой «демо» — тестовые.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: controller.leaveFamily,
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Выйти из семьи (вернуться к выбору)'),
        ),
      ],
    );
  }
}
